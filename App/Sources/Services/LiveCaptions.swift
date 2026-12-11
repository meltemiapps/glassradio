#if !os(tvOS)
import AVFoundation
import Foundation
import Speech
import StreamKit
import RadioBrowserKit

/// Live captions: on-device transcription of what is said on the station that is playing.
///
/// `CaptionFeed` opens the playing stream a second time and decodes it (MP3, AAC, HLS), the audio is converted to the
/// format the speech model wants and fed to `SpeechAnalyzer` with a `SpeechTranscriber`. Transcription runs on this
/// device; the only extra network use is that second copy of the stream while captions are on, and Apple's one-time
/// download of the language model. Off until the listener turns captions on, and switched off again when playback
/// stops. Encrypted or fragmented-MP4 HLS streams can't be read and say so.
@MainActor
@Observable
final class LiveCaptions {
    enum Status: Equatable {
        case off
        case preparing
        case listening
        case unavailable(String)
    }

    private(set) var status: Status = .off
    /// Finished sentences, newest last (the last 30 are kept).
    private(set) var lines: [String] = []
    /// The words still being recognised.
    private(set) var partial = ""

    var isOn: Bool { status != .off }

    private weak var player: RadioPlayer?
    private var feed: CaptionFeed?
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private var startTask: Task<Void, Never>?
    private var watchTask: Task<Void, Never>?

    func toggle(player: RadioPlayer, station: Station?) {
        if isOn { stop() } else { start(player: player, station: station) }
    }

    func start(player: RadioPlayer, station: Station?) {
        stop()
        self.player = player
        status = .preparing
        startTask = Task { await self.prepare(player: player, station: station) }
    }

    func stop() {
        startTask?.cancel(); startTask = nil
        watchTask?.cancel(); watchTask = nil
        resultsTask?.cancel(); resultsTask = nil
        feed?.stop(); feed = nil
        input?.finish(); input = nil
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        analyzer = nil
        lines = []
        partial = ""
        status = .off
    }

    private func prepare(player: RadioPlayer, station: Station?) async {
        guard SpeechTranscriber.isAvailable else {
            status = .unavailable(String(localized: "Live captions aren't available on this device."))
            return
        }
        guard let locale = await Self.locale(for: station) else {
            status = .unavailable(String(localized: "Live captions don't support this station's language yet."))
            return
        }
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [],
                                            reportingOptions: [.volatileResults], attributeOptions: [])
        do {
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                try await request.downloadAndInstall()
            }
        } catch {
            status = .unavailable(String(localized: "The speech model for this language couldn't be downloaded. Try again later."))
            return
        }
        guard !Task.isCancelled,
              let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            if !Task.isCancelled { status = .unavailable(String(localized: "Live captions aren't available on this device.")) }
            return
        }

        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingNewest(200))
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        do {
            try await analyzer.start(inputSequence: stream)
        } catch {
            status = .unavailable(String(localized: "Live captions couldn't start."))
            return
        }
        guard !Task.isCancelled else { continuation.finish(); return }
        self.analyzer = analyzer
        self.input = continuation

        let converter = CaptionAudioConverter(target: format)
        // The resolved stream URL appears once the player has loaded the station.
        var streamURL = player.currentStreamURL
        for _ in 0..<40 where streamURL == nil {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            streamURL = player.currentStreamURL
        }
        guard let streamURL else {
            status = .unavailable(String(localized: "Live captions couldn't start."))
            return
        }
        let feed = CaptionFeed(url: streamURL) { buffer in
            if let converted = converter.convert(buffer) { continuation.yield(AnalyzerInput(buffer: converted)) }
        }
        feed.start()
        self.feed = feed
        status = .listening

        resultsTask = Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard let self else { return }
                    #if DEBUG
                    if result.isFinal { NSLog("GRCaption: %@", text) }
                    #endif
                    if result.isFinal {
                        if !text.isEmpty { self.lines.append(text) }
                        if self.lines.count > 30 { self.lines.removeFirst(self.lines.count - 30) }
                        self.partial = ""
                    } else {
                        self.partial = text
                    }
                }
            } catch {}
        }
        // If no audio reaches the speech model after the stream has played for a while, say so instead of
        // "Listening" forever (an encrypted stream, or a format the feed can't decode).
        watchTask = Task { [weak self] in
            var playingSeconds = 0
            for _ in 0..<60 {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled, self.status == .listening else { return }
                if converter.receivedBuffers > 0 { return }
                playingSeconds = player.state == .playing ? playingSeconds + 1 : 0
                if playingSeconds >= 12 { break }
            }
            guard let self, !Task.isCancelled, self.status == .listening, converter.receivedBuffers == 0 else { return }
            self.stop()
            self.status = .unavailable(String(localized: "This station's stream format can't be captioned."))
        }
    }

    /// The station's language if the speech model supports it, else the listener's own language.
    private static func locale(for station: Station?) async -> Locale? {
        var candidates: [Locale] = []
        for code in station?.languageCodes ?? [] where !code.isEmpty {
            candidates.append(Locale(identifier: code == "es" ? "es-MX" : code))
        }
        for name in station?.languages ?? [] {
            switch name.lowercased() {
            case "greek", "ελληνικά": candidates.append(Locale(identifier: "el-GR"))
            case "spanish", "español", "espanol": candidates.append(Locale(identifier: "es-MX"))
            case "english": candidates.append(Locale(identifier: station?.countryCode == "US" ? "en-US" : "en-GB"))
            default: break
            }
        }
        candidates.append(Locale.current)
        for candidate in candidates {
            if let supported = await SpeechTranscriber.supportedLocale(equivalentTo: candidate) { return supported }
        }
        return nil
    }
}

/// Converts tapped stream audio to the speech model's format. Used on the audio thread.
nonisolated final class CaptionAudioConverter: @unchecked Sendable {
    private let target: AVAudioFormat
    private var converter: AVAudioConverter?
    private let lock = NSLock()

    init(target: AVAudioFormat) { self.target = target }

    private var received = 0
    /// How many audio buffers have arrived from the stream.
    var receivedBuffers: Int { lock.lock(); defer { lock.unlock() }; return received }

    func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        lock.lock(); defer { lock.unlock() }
        received += 1
        if buffer.format == target { return buffer }
        if converter == nil || converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: target)
        }
        guard let converter else { return nil }
        let ratio = target.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, outStatus in
            if supplied { outStatus.pointee = .noDataNow; return nil }
            supplied = true
            outStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, output.frameLength > 0 else { return nil }
        return output
    }
}
#endif
