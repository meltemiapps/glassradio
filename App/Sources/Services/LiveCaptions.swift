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

    /// The language captions listen for: nil follows the station (its language, then its country, then yours).
    var languageChoice: String? = UserDefaults.standard.string(forKey: "captionsLanguage") {
        didSet { UserDefaults.standard.set(languageChoice, forKey: "captionsLanguage") }
    }
    /// The language being transcribed now, for the panel.
    private(set) var activeLanguage: Locale?
    /// Languages offered in the panel's menu: the app's own three.
    static let menuLanguages = ["en-GB", "el-GR", "es-MX"]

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
        guard let engine = await Self.engine(for: station, choice: languageChoice) else {
            status = .unavailable(String(localized: "Live captions don't support this station's language yet."))
            return
        }
        activeLanguage = engine.locale
        do {
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [engine.module]) {
                try await request.downloadAndInstall()
            }
        } catch {
            status = .unavailable(String(localized: "The speech model for this language couldn't be downloaded. Try again later."))
            return
        }
        guard !Task.isCancelled,
              let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [engine.module]) else {
            if !Task.isCancelled { status = .unavailable(String(localized: "Live captions aren't available on this device.")) }
            return
        }

        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingNewest(200))
        let analyzer = SpeechAnalyzer(modules: [engine.module])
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
            let show: @MainActor (String, Bool) -> Void = { text, isFinal in
                guard let self else { return }
                if isFinal {
                    if !text.isEmpty { self.lines.append(text) }
                    if self.lines.count > 30 { self.lines.removeFirst(self.lines.count - 30) }
                    self.partial = ""
                } else {
                    self.partial = text
                }
            }
            do {
                switch engine {
                case .speech(let transcriber, _):
                    for try await result in transcriber.results {
                        show(String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines), result.isFinal)
                    }
                case .dictation(let transcriber, _):
                    for try await result in transcriber.results {
                        show(String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines), result.isFinal)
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

    /// The speech model for one language. `SpeechTranscriber` is Apple's newer model but covers fewer languages (no Greek);
    /// `DictationTranscriber` covers the rest, Greek included.
    enum Engine {
        case speech(SpeechTranscriber, Locale)
        case dictation(DictationTranscriber, Locale)

        var module: any SpeechModule {
            switch self {
            case .speech(let module, _): module
            case .dictation(let module, _): module
            }
        }
        var locale: Locale {
            switch self {
            case .speech(_, let locale), .dictation(_, let locale): locale
            }
        }
    }

    /// The listener's choice if any; else the station's language, then its country's, then the listener's own.
    static func engine(for station: Station?, choice: String?) async -> Engine? {
        let speechLocales = await SpeechTranscriber.supportedLocales
        let dictationLocales = await DictationTranscriber.supportedLocales
        for candidate in candidates(for: station, choice: choice) {
            if let locale = match(candidate, in: speechLocales) {
                return .speech(SpeechTranscriber(locale: locale, transcriptionOptions: [],
                                                 reportingOptions: [.volatileResults], attributeOptions: []), locale)
            }
            if let locale = match(candidate, in: dictationLocales) {
                return .dictation(DictationTranscriber(locale: locale, contentHints: [], transcriptionOptions: [.punctuation],
                                                       reportingOptions: [.volatileResults, .frequentFinalization],
                                                       attributeOptions: []), locale)
            }
        }
        return nil
    }

    /// Same language, preferring the same region.
    static func match(_ wanted: Locale, in available: [Locale]) -> Locale? {
        guard let language = wanted.language.languageCode else { return nil }
        let sameLanguage = available.filter { $0.language.languageCode == language }
        return sameLanguage.first { $0.region == wanted.region } ?? sameLanguage.first
    }

    static func candidates(for station: Station?, choice: String?) -> [Locale] {
        if let choice { return [Locale(identifier: choice)] }
        var candidates: [Locale] = []
        let country = station?.countryCode.uppercased() ?? ""
        func region(for language: String) -> String {
            switch (language, country) {
            case ("el", _): "el-GR"
            case ("es", "ES"): "es-ES"
            case ("es", _): "es-MX"
            case ("en", "US"): "en-US"
            case ("en", "AU"), ("en", "CA"), ("en", "IE"), ("en", "IN"), ("en", "NZ"), ("en", "ZA"): "en-\(country)"
            case ("en", _): "en-GB"
            default: country.isEmpty ? language : "\(language)-\(country)"
            }
        }
        for code in station?.languageCodes ?? [] where !code.isEmpty {
            candidates.append(Locale(identifier: region(for: code.lowercased())))
        }
        for name in station?.languages ?? [] {
            switch name.lowercased() {
            case "greek", "ελληνικά": candidates.append(Locale(identifier: "el-GR"))
            case "spanish", "español", "espanol": candidates.append(Locale(identifier: region(for: "es")))
            case "english": candidates.append(Locale(identifier: region(for: "en")))
            default: break
            }
        }
        // No language on the station: guess from its country.
        switch country {
        case "GR", "CY": candidates.append(Locale(identifier: "el-GR"))
        case "MX": candidates.append(Locale(identifier: "es-MX"))
        case "ES": candidates.append(Locale(identifier: "es-ES"))
        case "AR", "CL", "CO", "PE", "VE", "EC", "GT", "CU", "BO", "DO", "HN", "PY", "SV", "NI", "CR", "PA", "UY":
            candidates.append(Locale(identifier: "es-MX"))
        case "GB", "IE": candidates.append(Locale(identifier: "en-GB"))
        case "US": candidates.append(Locale(identifier: "en-US"))
        default: break
        }
        candidates.append(Locale.current)
        return candidates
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
