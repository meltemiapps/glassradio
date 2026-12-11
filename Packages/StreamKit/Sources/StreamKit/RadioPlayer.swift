import Foundation
import AVFoundation
import MediaPlayer
import Observation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// What the player needs to know about a station. The app maps its own station type onto this.
public struct PlayableStation: Equatable, Hashable, Sendable, Codable, Identifiable {
    public var id: String
    public var name: String
    public var streamURL: URL
    public var artworkURL: URL?
    /// Shown under the station name on the lock screen when no song title is known (for example the city).
    public var subtitle: String?
    /// A recorded show (podcast episode) rather than a live stream: it can pause in place and seek.
    public var isOnDemand: Bool
    /// For on-demand shows, the station the show belongs to.
    public var stationID: String?

    public init(id: String, name: String, streamURL: URL, artworkURL: URL? = nil, subtitle: String? = nil,
                isOnDemand: Bool = false, stationID: String? = nil) {
        self.id = id; self.name = name; self.streamURL = streamURL; self.artworkURL = artworkURL; self.subtitle = subtitle
        self.isOnDemand = isOnDemand; self.stationID = stationID
    }
}

/// Live radio playback.
///
/// One `AVPlayer` plays MP3, AAC and HLS streams. Song titles come from in-stream metadata (ICY for Shoutcast and
/// Icecast, ID3 for HLS). A dropped or stalled stream is retried with backoff (`ReconnectPolicy`). The lock screen,
/// Control Centre, headphones and the Mac's media keys drive the player through `MPRemoteCommandCenter`.
@MainActor
@Observable
public final class RadioPlayer {
    public enum State: Equatable, Sendable {
        case idle
        case connecting
        case playing
        case paused
        case reconnecting(attempt: Int)
        case failed(Problem)

        /// Audio is playing or about to.
        public var isActive: Bool {
            switch self {
            case .connecting, .playing, .reconnecting: true
            default: false
            }
        }
    }

    public enum Problem: Equatable, Sendable {
        /// The server didn't answer or kept dropping the connection.
        case unreachable
        /// The stream is in a format Apple's player can't decode.
        case unsupportedFormat
        /// The device is offline.
        case offline
    }

    // MARK: Observable state

    public private(set) var state: State = .idle
    public private(set) var station: PlayableStation?
    public private(set) var track: TrackInfo?
    public private(set) var sleepTimerEndsAt: Date?
    /// Recent song titles for this session, newest first (at most 20).
    public private(set) var trackHistory: [TrackInfo] = []
    /// Position and length of an on-demand show, in seconds (0 for live streams).
    public private(set) var position: TimeInterval = 0
    public private(set) var duration: TimeInterval = 0

    // MARK: Settings

    /// Seconds of audio to buffer ahead; 0 lets the system decide.
    public var bufferSeconds: Double = 0
    /// Ask HLS streams for their lowest bit rate and don't let the system wait for a big buffer.
    public var lowDataMode = false
    public var reconnectPolicy = ReconnectPolicy()
    /// Silences output without changing state. Used by UI tests and previews.
    public var isMuted = false { didSet { player.isMuted = isMuted } }

    // MARK: Hooks for the app

    /// Called for the remote "next track" and "previous track" commands (next or previous favourite).
    public var onNext: (() -> Void)?
    public var onPrevious: (() -> Void)?
    /// Returns artwork image data for the lock screen.
    public var artworkLoader: (@Sendable (PlayableStation) async -> Data?)?
    /// Called whenever station, state or track changes, for widgets, Live Activities and Handoff.
    public var onChange: (() -> Void)?
    /// Rewrites a stream URL before playing. Debug builds use it to play bundled sample audio for fictional
    /// stations (screenshots and UI tests); release builds never set it.
    public var streamURLOverride: (@Sendable (URL) -> URL)?

    /// Receives the decoded audio while set (live captions). `nil` removes the tap.
    public private(set) var audioTap: AudioTapHandler?
    /// Whether the current stream can be tapped (false for HLS, or before the stream has loaded).
    public private(set) var isAudioTapAvailable = false

    public func setAudioTap(_ handler: AudioTapHandler?) {
        audioTap = handler
        if let item = player.currentItem { applyAudioTap(to: item, generation: generation) }
    }

    /// The HLS reader (`HLSAudioReader` on OS 27 and later) for the current item, if captions are reading HLS audio.
    private var hlsReader: AnyObject?

    private func stopHLSReader() {
        #if !os(watchOS)
        if #available(iOS 27.0, macOS 27.0, tvOS 27.0, *), let reader = hlsReader as? HLSAudioReader {
            reader.stop(item: player.currentItem)
        }
        #endif
        hlsReader = nil
    }

    private static func isHLS(_ item: AVPlayerItem) -> Bool {
        guard let url = (item.asset as? AVURLAsset)?.url else { return false }
        let text = url.absoluteString.lowercased()
        return url.pathExtension.lowercased() == "m3u8" || text.contains(".m3u8") || text.contains("format=m3u8")
    }

    private func applyAudioTap(to item: AVPlayerItem, generation gen: Int) {
        guard let handler = audioTap else {
            item.audioMix = nil
            stopHLSReader()
            isAudioTapAvailable = false
            return
        }
        // HLS: an audio-mix tap gets no audio. Read the decoded audio from a sample-buffer output instead (OS 27+).
        if Self.isHLS(item) {
            guard hlsReader == nil else { return }
            #if !os(watchOS)
            if #available(iOS 27.0, macOS 27.0, tvOS 27.0, *), let reader = HLSAudioReader(item: item, handler: handler) {
                hlsReader = reader
                isAudioTapAvailable = true
                return
            }
            #endif
            isAudioTapAvailable = false
            return
        }
        guard item.audioMix == nil else { return }
        // A live stream's tracks appear only once it plays, and a tap added to a playing stream receives nothing.
        // So wait for the audio track, then restart the same stream with the tap in place (a short rebuffer).
        Task { @MainActor [weak self] in
            for _ in 0..<40 {
                guard let self, gen == self.generation, self.audioTap != nil, self.player.currentItem === item else { return }
                if let track = item.tracks.compactMap(\.assetTrack).first(where: { $0.mediaType == .audio }) {
                    guard let mix = AudioTap.audioMix(for: track, handler: handler) else { return }
                    if (item.asset as? AVURLAsset)?.url.isFileURL == true {
                        item.audioMix = mix
                        self.isAudioTapAvailable = true
                    } else {
                        self.start(item.asset, audioMix: mix, generation: gen)
                    }
                    return
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    // MARK: Private

    private let player = AVPlayer()
    private var generation = 0
    private var attempt = 0
    private var observations: [NSKeyValueObservation] = []
    private var notificationTokens: [any NSObjectProtocol] = []
    private var reconnectTask: Task<Void, Never>?
    private var stallTask: Task<Void, Never>?
    private var sleepTask: Task<Void, Never>?
    private var stableTask: Task<Void, Never>?
    private var metadataRelay: MetadataRelay?
    private var artworkData: Data?
    private var userPaused = false
    private let resolver = StreamResolver()

    public init(registerRemoteCommands: Bool = true) {
        player.automaticallyWaitsToMinimizeStalling = true
        player.allowsExternalPlayback = true
        if registerRemoteCommands { setUpRemoteCommands() }
        #if os(iOS)
        observeAudioSession()
        #endif
        observePlayer()
    }

    // MARK: Transport

    public func play(_ station: PlayableStation) {
        if self.station?.id == station.id, state == .playing { return }
        if self.station?.id == station.id, state == .paused { resume(); return }
        self.station = station
        track = nil
        trackHistory = []
        position = 0
        duration = 0
        artworkData = nil
        attempt = 0
        userPaused = false
        reconnectTask?.cancel()
        start()
        loadArtwork()
    }

    public func pause() {
        guard let station else { return }
        userPaused = true
        reconnectTask?.cancel()
        if station.isOnDemand, player.currentItem != nil {
            player.pause()
            state = .paused
            updateNowPlaying()
            changed()
            return
        }
        // A live stream can't be paused and resumed in place without falling behind; drop the item and reconnect
        // on resume, so "play" always means "live".
        player.pause()
        player.replaceCurrentItem(with: nil)
        generation += 1
        state = .paused
        updateNowPlaying()
        changed()
    }

    public func resume() {
        guard let station else { return }
        userPaused = false
        attempt = 0
        if station.isOnDemand, player.currentItem != nil {
            player.play()
            return
        }
        start()
    }

    /// Jumps to a time in an on-demand show (chapters, transcript lines). Live streams ignore it.
    public func seek(to seconds: TimeInterval) {
        guard station?.isOnDemand == true, player.currentItem != nil else { return }
        let target = max(0, duration > 0 ? min(seconds, duration - 1) : seconds)
        position = target
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        if userPaused { resume() }
        updateNowPlaying()
    }

    public func togglePlayPause() {
        if state.isActive { pause() } else { resume() }
    }

    /// Stops and forgets the station (the mini player disappears).
    public func stop() {
        userPaused = true
        reconnectTask?.cancel()
        sleepTask?.cancel()
        sleepTimerEndsAt = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        generation += 1
        station = nil
        track = nil
        state = .idle
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        #if os(macOS)
        MPNowPlayingInfoCenter.default().playbackState = .stopped
        #endif
        #if os(iOS)
        if #available(iOS 27, *) {
            // Asynchronous: deactivation can take a while and must not block the main thread.
            AVAudioSession.sharedInstance().deactivate(options: .notifyOthersOnDeactivation) { _, _ in }
        } else {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        #endif
        changed()
    }

    // MARK: Sleep timer

    /// Stops playback after `minutes`, fading out over the last ten seconds. Pass nil to cancel.
    public func setSleepTimer(minutes: Int?) {
        sleepTask?.cancel()
        guard let minutes, minutes > 0 else { sleepTimerEndsAt = nil; changed(); return }
        let end = Date().addingTimeInterval(TimeInterval(minutes * 60))
        sleepTimerEndsAt = end
        sleepTask = Task { [weak self] in
            let fadeStart = end.addingTimeInterval(-10)
            try? await Task.sleep(for: .seconds(max(0, fadeStart.timeIntervalSinceNow)))
            guard !Task.isCancelled, let self else { return }
            for step in stride(from: 1.0, through: 0.0, by: -0.1) {
                self.player.volume = Float(step)
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { self.player.volume = 1; return }
            }
            self.pause()
            self.player.volume = 1
            self.sleepTimerEndsAt = nil
            self.changed()
        }
        changed()
    }

    // MARK: Connecting

    private func start() {
        guard let station else { return }
        generation += 1
        let gen = generation
        state = attempt == 0 ? .connecting : .reconnecting(attempt: attempt)
        changed()
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, policy: .longFormAudio)
        if #available(iOS 27, *) {
            session.activate(options: []) { _, _ in }
        } else {
            try? session.setActive(true)
        }
        #endif
        Task { [weak self] in
            guard let self else { return }
            let source = self.streamURLOverride?(station.streamURL) ?? station.streamURL
            let url = source.isFileURL ? source : await self.resolver.resolve(source)
            guard gen == self.generation else { return }
            self.load(url, generation: gen)
        }
    }

    private func load(_ url: URL, generation gen: Int) {
        let asset = AVURLAsset(url: url, options: [AVURLAssetHTTPUserAgentKey: "GlassRadio/1.0"])
        start(asset, audioMix: nil, generation: gen)
    }

    private func start(_ asset: AVAsset, audioMix: AVAudioMix?, generation gen: Int) {
        let item = AVPlayerItem(asset: asset)
        item.audioMix = audioMix
        item.preferredForwardBufferDuration = bufferSeconds
        if lowDataMode {
            item.preferredPeakBitRate = 64_000
        }
        player.automaticallyWaitsToMinimizeStalling = !lowDataMode || bufferSeconds > 0

        let relay = MetadataRelay { [weak self] track in
            Task { @MainActor in
                guard let self, gen == self.generation else { return }
                self.receive(track)
            }
        }
        let output = AVPlayerItemMetadataOutput(identifiers: nil)
        output.setDelegate(relay, queue: .main)
        item.add(output)
        metadataRelay = relay

        observeItem(item, generation: gen)
        stopHLSReader()
        isAudioTapAvailable = audioMix != nil
        if audioTap != nil, audioMix == nil { applyAudioTap(to: item, generation: gen) }
        player.replaceCurrentItem(with: item)
        player.isMuted = isMuted
        player.play()
    }

    private func receive(_ new: TrackInfo?) {
        guard let new, new != track else { return }
        track = new
        trackHistory.removeAll { $0 == new }
        trackHistory.insert(new, at: 0)
        if trackHistory.count > 20 { trackHistory.removeLast(trackHistory.count - 20) }
        updateNowPlaying()
        changed()
    }

    private func observeItem(_ item: AVPlayerItem, generation gen: Int) {
        observations = [
            item.observe(\.status, options: [.new]) { [weak self] item, _ in
                let status = item.status
                let error = item.error
                Task { @MainActor in
                    guard let self, gen == self.generation else { return }
                    if status == .failed { self.handleFailure(error) }
                }
            }
        ]
        for token in notificationTokens { NotificationCenter.default.removeObserver(token) }
        let center = NotificationCenter.default
        notificationTokens = [
            center.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main) { [weak self] note in
                let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? any Error
                let message = error.map { String(describing: $0) }
                MainActor.assumeIsolated {
                    guard let self, gen == self.generation else { return }
                    self.handleFailure(message.map { StreamError(description: $0) })
                }
            },
            // A live stream that "ends" has dropped.
            center.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, gen == self.generation else { return }
                    self.handleFailure(nil)
                }
            }
        ]
    }

    private var timeObserver: Any?

    private func observePlayer() {
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, self.station?.isOnDemand == true else { return }
                self.position = time.seconds.isFinite ? time.seconds : 0
                if let d = self.player.currentItem?.duration.seconds, d.isFinite, d > 0, d != self.duration {
                    self.duration = d
                    self.updateNowPlaying()
                }
            }
        }
        let observation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            let status = player.timeControlStatus
            Task { @MainActor in self?.timeControlChanged(status) }
        }
        observations.append(observation)
        playerObservation = observation
    }
    private var playerObservation: NSKeyValueObservation?

    private func timeControlChanged(_ status: AVPlayer.TimeControlStatus) {
        guard station != nil, !userPaused else { return }
        switch status {
        case .playing:
            stallTask?.cancel()
            if state != .playing {
                state = .playing
                updateNowPlaying()
                changed()
            }
            // Reset the backoff once the stream has stayed up for a while.
            stableTask?.cancel()
            stableTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(20))
                guard !Task.isCancelled else { return }
                self?.attempt = 0
            }
        case .waitingToPlayAtSpecifiedRate:
            // Buffering. If it lasts, the connection is probably dead: reconnect.
            stallTask?.cancel()
            let gen = generation
            stallTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled, let self, gen == self.generation,
                      self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate else { return }
                self.handleFailure(nil)
            }
        case .paused:
            break
        @unknown default:
            break
        }
    }

    private func handleFailure(_ error: (any Error)?) {
        guard station != nil, !userPaused else { return }
        player.pause()
        player.replaceCurrentItem(with: nil)
        let gen = generation + 1
        generation = gen

        if let error, Self.isUnsupportedFormat(error) {
            state = .failed(.unsupportedFormat)
            updateNowPlaying(); changed()
            return
        }
        if station?.isOnDemand == true, error == nil {
            // An on-demand show that ends has simply finished.
            state = .paused
            userPaused = true
            updateNowPlaying(); changed()
            return
        }
        attempt += 1
        guard let delay = reconnectPolicy.delay(forAttempt: attempt, random: Double.random(in: 0...1)) else {
            state = .failed(Self.isOffline(error) ? .offline : .unreachable)
            updateNowPlaying(); changed()
            return
        }
        state = .reconnecting(attempt: attempt)
        changed()
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, gen == self.generation, !self.userPaused else { return }
            self.start()
        }
    }

    static func isUnsupportedFormat(_ error: any Error) -> Bool {
        let ns = error as NSError
        return ns.domain == AVFoundationErrorDomain
            && [AVError.Code.fileFormatNotRecognized.rawValue, AVError.Code.decoderNotFound.rawValue,
                AVError.Code.failedToParse.rawValue].contains(ns.code)
    }

    static func isOffline(_ error: (any Error)?) -> Bool {
        guard let ns = error as NSError? else { return false }
        return ns.domain == NSURLErrorDomain && [NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost,
                                                NSURLErrorDataNotAllowed].contains(ns.code)
    }

    private func changed() { onChange?() }

    // MARK: Lock screen and remote commands

    private func setUpRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        center.stopCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onNext?() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onPrevious?() }
            return .success
        }
        // Live radio can't seek or skip by time; recorded shows can scrub (enabled per item).
        for command in [center.seekForwardCommand, center.seekBackwardCommand, center.skipForwardCommand,
                        center.skipBackwardCommand, center.changePlaybackPositionCommand, center.changePlaybackRateCommand] {
            command.isEnabled = false
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let time = event.positionTime
            Task { @MainActor in self?.seek(to: time) }
            return .success
        }
    }

    private func updateNowPlaying() {
        guard let station else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track?.title ?? station.name,
            MPMediaItemPropertyArtist: track?.artist ?? (track == nil ? (station.subtitle ?? "") : station.name),
            MPMediaItemPropertyAlbumTitle: station.name,
            MPNowPlayingInfoPropertyIsLiveStream: !station.isOnDemand,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyPlaybackRate: state == .playing ? 1.0 : 0.0
        ]
        if station.isOnDemand {
            info[MPMediaItemPropertyPlaybackDuration] = duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
        }
        MPRemoteCommandCenter.shared().changePlaybackPositionCommand.isEnabled = station.isOnDemand
        if let data = artworkData, let artwork = Self.artwork(from: data) {
            info[MPMediaItemPropertyArtwork] = artwork
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        #if os(macOS)
        MPNowPlayingInfoCenter.default().playbackState = state == .playing ? .playing : .paused
        #endif
    }

    private func loadArtwork() {
        guard let station, let loader = artworkLoader else { return }
        Task { [weak self] in
            let data = await loader(station)
            guard let self, self.station?.id == station.id else { return }
            self.artworkData = data
            self.updateNowPlaying()
        }
    }

    nonisolated static func artwork(from data: Data) -> MPMediaItemArtwork? {
        #if canImport(UIKit)
        guard let image = UIImage(data: data) else { return nil }
        return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        #elseif canImport(AppKit)
        guard let image = NSImage(data: data) else { return nil }
        return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        #else
        return nil
        #endif
    }

    // MARK: Audio session (iOS)

    #if os(iOS)
    private func observeAudioSession() {
        let center = NotificationCenter.default
        notificationTokensSession = [
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
                let typeValue = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                let optionsValue = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
                MainActor.assumeIsolated {
                    guard let self, let typeValue, let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
                    switch type {
                    case .began:
                        if self.state.isActive { self.pause(); self.resumeAfterInterruption = true }
                    case .ended:
                        let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue ?? 0)
                        if self.resumeAfterInterruption, options.contains(.shouldResume) { self.resume() }
                        self.resumeAfterInterruption = false
                    @unknown default: break
                    }
                }
            },
            // Headphones unplugged: pause, as every audio app does.
            center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
                let reasonValue = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                MainActor.assumeIsolated {
                    guard let self, let reasonValue,
                          AVAudioSession.RouteChangeReason(rawValue: reasonValue) == .oldDeviceUnavailable,
                          self.state.isActive else { return }
                    self.pause()
                }
            }
        ]
    }
    private var notificationTokensSession: [any NSObjectProtocol] = []
    private var resumeAfterInterruption = false
    #endif
}

struct StreamError: Error, CustomStringConvertible { var description: String }

/// Receives timed metadata from AVFoundation on the main queue and turns it into a `TrackInfo`.
final class MetadataRelay: NSObject, AVPlayerItemMetadataOutputPushDelegate, @unchecked Sendable {
    let handler: @Sendable (TrackInfo?) -> Void
    init(handler: @escaping @Sendable (TrackInfo?) -> Void) { self.handler = handler }

    func metadataOutput(_ output: AVPlayerItemMetadataOutput, didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup],
                        from track: AVPlayerItemTrack?) {
        // AVMetadataItem is immutable but not marked Sendable; it is only read on the task below.
        nonisolated(unsafe) let items = groups.flatMap(\.items)
        let handler = handler
        Task {
            handler(await Self.track(from: items))
        }
    }

    static func track(from items: [AVMetadataItem]) async -> TrackInfo? {
        var title: String?
        var artist: String?
        for item in items {
            let identifier = item.identifier?.rawValue ?? ""
            let value = try? await item.load(.stringValue)
            guard let value, !value.isEmpty else { continue }
            if identifier.localizedCaseInsensitiveContains("StreamTitle") {
                return ICYMetadata.track(fromTitle: value)
            }
            if item.commonKey == .commonKeyTitle || identifier.hasSuffix("TIT2") { title = value }
            if item.commonKey == .commonKeyArtist || identifier.hasSuffix("TPE1") { artist = value }
        }
        guard let title else { return nil }
        if artist == nil { return ICYMetadata.track(fromTitle: title) }
        return TrackInfo(artist: artist, title: title)
    }
}
