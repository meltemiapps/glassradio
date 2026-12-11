#if !os(watchOS)
import AVFoundation
import AudioToolbox
import Foundation

/// The audio of a station, decoded to PCM for live captions, from a connection of its own.
///
/// The player's own audio can't be borrowed reliably: an audio-mix tap gets nothing from HLS, and on iPhone often nothing
/// from Icecast streams either. So while captions are on, this opens the stream a second time and decodes it here:
/// MP3 and AAC (Shoutcast, Icecast, plain files) through `AudioFileStream`, and HLS by reading the playlist and
/// demultiplexing the audio out of its MPEG-TS (or packed AAC/MP3) segments. It starts at the live edge, so captions
/// may run a few seconds ahead of or behind what is heard. Nothing is stored; it stops when captions are turned off.
public final class CaptionFeed: @unchecked Sendable {
    private let url: URL
    private let handler: AudioTapHandler
    private var task: Task<Void, Never>?

    public init(url: URL, handler: @escaping AudioTapHandler) {
        self.url = url
        self.handler = handler
    }

    public func start() {
        let url = url, handler = handler
        task = Task.detached(priority: .utility) {
            var attempt = 0
            while !Task.isCancelled && attempt < 5 {
                if await Self.isHLS(url) {
                    await Self.runHLS(url, handler: handler)
                } else {
                    await Self.runProgressive(url, handler: handler)
                }
                attempt += 1
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    public func stop() {
        task?.cancel()
        task = nil
    }

    deinit { task?.cancel() }

    // MARK: Progressive (Shoutcast, Icecast, files)

    static func isHLS(_ url: URL) async -> Bool {
        let text = url.absoluteString.lowercased()
        if text.contains(".m3u8") || text.contains("format=m3u8") { return true }
        // A few HLS streams hide behind plain paths: peek at the first bytes.
        guard let response = try? await CaptionHTTP.open(url, range: "bytes=0-15") else { return false }
        if let type = response.mimeType?.lowercased(), type.contains("mpegurl") { return true }
        var head = [UInt8]()
        do { for try await chunk in response.body { head += chunk; if head.count >= 7 { break } } } catch { return false }
        return head.count >= 7 && String(decoding: head.prefix(7), as: UTF8.self) == "#EXTM3U"
    }

    static func runProgressive(_ url: URL, handler: @escaping AudioTapHandler) async {
        guard let response = try? await CaptionHTTP.open(url) else { return }
        let decoder = PacketDecoder(hint: typeHint(mime: response.mimeType, url: url), handler: handler)
        do {
            for try await chunk in response.body {
                if Task.isCancelled { return }
                decoder.parse(chunk)
            }
        } catch {}
    }

    static func typeHint(mime: String?, url: URL) -> AudioFileTypeID {
        let mime = mime?.lowercased() ?? ""
        let ext = url.pathExtension.lowercased()
        if mime.contains("aac") || mime.contains("aacp") || ext == "aac" { return kAudioFileAAC_ADTSType }
        if mime.contains("mp4") || ext == "m4a" { return kAudioFileM4AType }
        return kAudioFileMP3Type
    }

    // MARK: HLS

    static func runHLS(_ start: URL, handler: @escaping AudioTapHandler) async {
        var playlistURL = start
        var seen = Set<String>()
        var seenOrder = [String]()
        var isFirstPass = true
        let demuxer = TSAudioDemuxer()
        var decoder: PacketDecoder?
        var failures = 0

        while !Task.isCancelled && failures < 5 {
            guard let data = try? await CaptionHTTP.data(playlistURL),
                  let text = String(bytes: data, encoding: .utf8) else {
                failures += 1
                try? await Task.sleep(for: .seconds(2))
                continue
            }
            let playlist = HLSPlaylist(text: text, base: playlistURL)
            if let variant = playlist.preferredVariant {
                playlistURL = variant
                continue
            }
            if playlist.isEncrypted || playlist.usesFragmentedMP4 { return }
            var segments = playlist.segments
            if isFirstPass {
                segments = Array(segments.suffix(2))
                isFirstPass = false
            }
            for segment in segments where !seen.contains(segment.absoluteString) {
                if Task.isCancelled { return }
                seen.insert(segment.absoluteString)
                seenOrder.append(segment.absoluteString)
                if seenOrder.count > 200 { seen.remove(seenOrder.removeFirst()) }
                guard let raw = try? await CaptionHTTP.data(segment) else { failures += 1; continue }
                failures = 0
                if raw.first == 0x47 {
                    let (audio, kind) = demuxer.audio(fromTransportStream: raw)
                    guard !audio.isEmpty else { continue }
                    if decoder == nil { decoder = PacketDecoder(hint: kind == .mp3 ? kAudioFileMP3Type : kAudioFileAAC_ADTSType, handler: handler) }
                    decoder?.parse(audio)
                } else {
                    // Packed audio (.aac, .mp3), usually after an ID3 timestamp tag.
                    let audio = stripID3(raw)
                    if decoder == nil {
                        let isADTS = audio.count > 1 && audio[0] == 0xFF && (audio[1] & 0xF6) == 0xF0
                        decoder = PacketDecoder(hint: isADTS ? kAudioFileAAC_ADTSType : kAudioFileMP3Type, handler: handler)
                    }
                    decoder?.parse(audio)
                }
            }
            if playlist.isFinished { return }
            try? await Task.sleep(for: .seconds(max(1, playlist.targetDuration / 2)))
        }
    }

    static func stripID3(_ bytes: [UInt8]) -> [UInt8] {
        var data = bytes[...]
        while data.count > 10, data[data.startIndex] == 0x49, data[data.startIndex + 1] == 0x44, data[data.startIndex + 2] == 0x33 {
            let s = data.startIndex
            let size = (Int(data[s + 6]) << 21) | (Int(data[s + 7]) << 14) | (Int(data[s + 8]) << 7) | Int(data[s + 9])
            let total = 10 + size
            guard total <= data.count else { break }
            data = data.dropFirst(total)
        }
        return Array(data)
    }
}

/// What a media or master playlist says, as far as captions need it.
struct HLSPlaylist {
    var segments: [URL] = []
    var targetDuration: Double = 6
    var isFinished = false
    var isEncrypted = false
    var usesFragmentedMP4 = false
    /// For a master playlist: an audio-only rendition if there is one, else the lowest-bandwidth variant.
    var preferredVariant: URL?

    init(text: String, base: URL) {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        var variants: [(bandwidth: Int, url: URL)] = []
        var audioRendition: URL?
        var pendingBandwidth: Int?
        for line in lines where !line.isEmpty {
            if line.hasPrefix("#EXT-X-TARGETDURATION:") {
                targetDuration = Double(line.dropFirst("#EXT-X-TARGETDURATION:".count)) ?? 6
            } else if line.hasPrefix("#EXT-X-ENDLIST") {
                isFinished = true
            } else if line.hasPrefix("#EXT-X-KEY:"), !line.contains("METHOD=NONE") {
                isEncrypted = true
            } else if line.hasPrefix("#EXT-X-MAP:") {
                usesFragmentedMP4 = true
            } else if line.hasPrefix("#EXT-X-MEDIA:"), line.contains("TYPE=AUDIO"), let uri = Self.attribute("URI", in: line) {
                audioRendition = URL(string: uri, relativeTo: base)?.absoluteURL
            } else if line.hasPrefix("#EXT-X-STREAM-INF:") {
                pendingBandwidth = Int(Self.attribute("BANDWIDTH", in: line) ?? "") ?? Int.max
            } else if !line.hasPrefix("#"), let url = URL(string: line, relativeTo: base)?.absoluteURL {
                if let bandwidth = pendingBandwidth {
                    variants.append((bandwidth, url))
                    pendingBandwidth = nil
                } else {
                    segments.append(url)
                }
            }
        }
        if !variants.isEmpty {
            preferredVariant = audioRendition ?? variants.min { $0.bandwidth < $1.bandwidth }?.url
        }
    }

    static func attribute(_ name: String, in line: String) -> String? {
        guard let range = line.range(of: name + "=") else { return nil }
        var rest = line[range.upperBound...]
        if rest.first == "\"" {
            rest = rest.dropFirst()
            return rest.firstIndex(of: "\"").map { String(rest[..<$0]) }
        }
        return String(rest.prefix { $0 != "," })
    }
}

/// Pulls the audio elementary stream (ADTS AAC or MP3) out of MPEG-TS segments.
final class TSAudioDemuxer {
    enum Kind { case aac, mp3 }
    private var pmtPID: Int?
    private var audioPID: Int?
    private var kind: Kind = .aac

    func audio(fromTransportStream data: [UInt8]) -> ([UInt8], Kind) {
        var output = [UInt8]()
        var offset = 0
        while offset + 188 <= data.count {
            defer { offset += 188 }
            guard data[offset] == 0x47 else { continue }
            let unitStart = data[offset + 1] & 0x40 != 0
            let pid = (Int(data[offset + 1] & 0x1F) << 8) | Int(data[offset + 2])
            let adaptation = (data[offset + 3] >> 4) & 0x3
            var payload = offset + 4
            if adaptation == 2 { continue }
            if adaptation == 3 { payload += 1 + Int(data[offset + 4]) }
            guard payload < offset + 188 else { continue }
            let end = offset + 188

            if pid == 0, unitStart {
                // PAT: first programme's PMT PID.
                let p = payload + 1 + Int(data[payload])
                if p + 12 <= end { pmtPID = (Int(data[p + 10] & 0x1F) << 8) | Int(data[p + 11]) }
            } else if pid == pmtPID, unitStart, audioPID == nil {
                let p = payload + 1 + Int(data[payload])
                guard p + 12 <= end else { continue }
                let sectionLength = (Int(data[p + 1] & 0x0F) << 8) | Int(data[p + 2])
                let programInfoLength = (Int(data[p + 10] & 0x0F) << 8) | Int(data[p + 11])
                var e = p + 12 + programInfoLength
                let sectionEnd = min(end, p + 3 + sectionLength - 4)
                while e + 5 <= sectionEnd {
                    let type = data[e]
                    let elementaryPID = (Int(data[e + 1] & 0x1F) << 8) | Int(data[e + 2])
                    let infoLength = (Int(data[e + 3] & 0x0F) << 8) | Int(data[e + 4])
                    if type == 0x0F { audioPID = elementaryPID; kind = .aac; break }
                    if type == 0x03 || type == 0x04 { audioPID = elementaryPID; kind = .mp3; break }
                    e += 5 + infoLength
                }
            } else if pid == audioPID {
                var p = payload
                if unitStart {
                    // PES header: 00 00 01, stream id, length (2), flags (2), header data length.
                    guard p + 9 <= end, data[p] == 0, data[p + 1] == 0, data[p + 2] == 1 else { continue }
                    p += 9 + Int(data[p + 8])
                }
                if p < end { output.append(contentsOf: data[p..<end]) }
            }
        }
        return (output, kind)
    }
}

/// Parses MP3 or AAC bytes into packets (`AudioFileStream`) and decodes them to mono Float32 PCM.
final class PacketDecoder {
    private var stream: AudioFileStreamID?
    private let handler: AudioTapHandler
    private var sourceFormat: AVAudioFormat?
    private var outputFormat: AVAudioFormat?
    private var converter: AVAudioConverter?
    private var maximumPacketSize: UInt32 = 2048

    init(hint: AudioFileTypeID, handler: @escaping AudioTapHandler) {
        self.handler = handler
        let me = Unmanaged.passUnretained(self).toOpaque()
        AudioFileStreamOpen(me, { client, stream, property, _ in
            Unmanaged<PacketDecoder>.fromOpaque(client).takeUnretainedValue().propertyChanged(stream, property)
        }, { client, byteCount, packetCount, data, descriptions in
            Unmanaged<PacketDecoder>.fromOpaque(client).takeUnretainedValue()
                .packets(byteCount: byteCount, packetCount: packetCount, data: data, descriptions: descriptions)
        }, hint, &stream)
    }

    deinit { if let stream { AudioFileStreamClose(stream) } }

    func parse(_ bytes: [UInt8]) {
        guard let stream, !bytes.isEmpty else { return }
        let status = bytes.withUnsafeBytes { AudioFileStreamParseBytes(stream, UInt32($0.count), $0.baseAddress, []) }
        if status != noErr {
            // Lost sync (a dropped segment, a bad frame): start again on the next bytes.
            _ = bytes.withUnsafeBytes { AudioFileStreamParseBytes(stream, UInt32($0.count), $0.baseAddress, .discontinuity) }
        }
    }

    private func propertyChanged(_ stream: AudioFileStreamID, _ property: AudioFileStreamPropertyID) {
        guard property == kAudioFileStreamProperty_ReadyToProducePackets else { return }
        var asbd = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioFileStreamGetProperty(stream, kAudioFileStreamProperty_DataFormat, &size, &asbd) == noErr else { return }
        var packetSize: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        if AudioFileStreamGetProperty(stream, kAudioFileStreamProperty_PacketSizeUpperBound, &size, &packetSize) == noErr, packetSize > 0 {
            maximumPacketSize = packetSize
        }
        guard let source = AVAudioFormat(streamDescription: &asbd),
              let output = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: asbd.mSampleRate, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: source, to: output) else { return }
        var cookieSize: UInt32 = 0
        if AudioFileStreamGetPropertyInfo(stream, kAudioFileStreamProperty_MagicCookieData, &cookieSize, nil) == noErr, cookieSize > 0 {
            var cookie = Data(count: Int(cookieSize))
            if cookie.withUnsafeMutableBytes({ AudioFileStreamGetProperty(stream, kAudioFileStreamProperty_MagicCookieData, &cookieSize, $0.baseAddress!) }) == noErr {
                converter.magicCookie = cookie
            }
        }
        converter.downmix = true
        sourceFormat = source
        outputFormat = output
        self.converter = converter
    }

    private func packets(byteCount: UInt32, packetCount: UInt32, data: UnsafeRawPointer,
                         descriptions: UnsafeMutablePointer<AudioStreamPacketDescription>?) {
        guard let sourceFormat, let outputFormat, let converter, packetCount > 0 else { return }
        let input = AVAudioCompressedBuffer(format: sourceFormat, packetCapacity: AVAudioPacketCount(packetCount),
                                            maximumPacketSize: Int(max(maximumPacketSize, byteCount)))
        memcpy(input.data, data, Int(byteCount))
        input.byteLength = byteCount
        input.packetCount = AVAudioPacketCount(packetCount)
        if let descriptions, let target = input.packetDescriptions {
            target.update(from: descriptions, count: Int(packetCount))
        } else if let target = input.packetDescriptions {
            let size = byteCount / packetCount
            for index in 0..<Int(packetCount) {
                target[index] = AudioStreamPacketDescription(mStartOffset: Int64(UInt32(index) * size), mVariableFramesInPacket: 0,
                                                             mDataByteSize: size)
            }
        }
        let framesPerPacket = max(sourceFormat.streamDescription.pointee.mFramesPerPacket, 1152)
        let capacity = AVAudioFrameCount(packetCount * framesPerPacket * 2)
        guard let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { return }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, outStatus in
            if supplied { outStatus.pointee = .noDataNow; return nil }
            supplied = true
            outStatus.pointee = .haveData
            return input
        }
        if status != .error, output.frameLength > 0 { handler(output) }
    }
}
#endif

#if !os(watchOS)
import Network

/// Fetches stream bytes for `CaptionFeed`. HTTPS goes through URLSession. Plain HTTP (common for Icecast and some HLS
/// CDNs) goes over a Network.framework connection: App Transport Security lets AVFoundation play plain-HTTP media but
/// not URLSession, and this second copy of the stream is media fetched only to transcribe it on the device.
enum CaptionHTTP {
    struct Response {
        var body: AsyncThrowingStream<[UInt8], any Error>
        var mimeType: String?
    }

    enum Failure: Error { case badResponse, tooManyRedirects }

    static func open(_ url: URL, range: String? = nil, redirects: Int = 0) async throws -> Response {
        guard redirects < 5 else { throw Failure.tooManyRedirects }
        if url.scheme?.lowercased() == "http" { return try await openPlain(url, range: range, redirects: redirects) }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("GlassRadio/1.0", forHTTPHeaderField: "User-Agent")
        if let range { request.setValue(range, forHTTPHeaderField: "Range") }
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { throw Failure.badResponse }
        let body = AsyncThrowingStream<[UInt8], any Error> { continuation in
            let task = Task {
                var chunk = [UInt8]()
                chunk.reserveCapacity(8192)
                do {
                    for try await byte in bytes {
                        chunk.append(byte)
                        if chunk.count >= 8192 { continuation.yield(chunk); chunk.removeAll(keepingCapacity: true) }
                    }
                    if !chunk.isEmpty { continuation.yield(chunk) }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
        return Response(body: body, mimeType: response.mimeType)
    }

    static func data(_ url: URL) async throws -> [UInt8] {
        var all = [UInt8]()
        for try await chunk in try await open(url).body {
            all.append(contentsOf: chunk)
            if all.count > 64_000_000 { break }
        }
        return all
    }

    // MARK: Plain HTTP over Network.framework

    private final class Connection: @unchecked Sendable {
        let connection: NWConnection
        init(host: String, port: UInt16) {
            connection = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port) ?? 80, using: .tcp)
            connection.start(queue: DispatchQueue(label: "GlassRadio.CaptionHTTP"))
        }
        func send(_ data: Data) async throws {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                connection.send(content: data, completion: .contentProcessed { error in
                    if let error { continuation.resume(throwing: error) } else { continuation.resume() }
                })
            }
        }
        /// The next bytes, or nil at the end of the stream.
        func receive() async throws -> [UInt8]? {
            try await withCheckedThrowingContinuation { continuation in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
                    if let data, !data.isEmpty { continuation.resume(returning: [UInt8](data)) }
                    else if let error { continuation.resume(throwing: error) }
                    else if isComplete { continuation.resume(returning: nil) }
                    else { continuation.resume(returning: []) }
                }
            }
        }
        func cancel() { connection.cancel() }
    }

    private static func openPlain(_ url: URL, range: String?, redirects: Int) async throws -> Response {
        guard let host = url.host() else { throw Failure.badResponse }
        let connection = Connection(host: host, port: UInt16(url.port ?? 80))
        var path = url.path(percentEncoded: true)
        if path.isEmpty { path = "/" }
        if let query = url.query(percentEncoded: true) { path += "?" + query }
        var head = "GET \(path) HTTP/1.1\r\nHost: \(host)\r\nUser-Agent: GlassRadio/1.0\r\nAccept: */*\r\nConnection: close\r\n"
        if let range { head += "Range: \(range)\r\n" }
        head += "\r\n"
        do {
            try await connection.send(Data(head.utf8))
            // Read the status line and headers.
            var buffer = [UInt8]()
            var headerEnd: Int?
            while headerEnd == nil {
                guard let more = try await connection.receive() else { throw Failure.badResponse }
                buffer += more
                headerEnd = Self.find([13, 10, 13, 10], in: buffer)
                if buffer.count > 32_768 && headerEnd == nil { throw Failure.badResponse }
            }
            let end = headerEnd!
            let headerText = String(decoding: buffer[..<end], as: UTF8.self)
            let rest = Array(buffer[(end + 4)...])
            let lines = headerText.components(separatedBy: "\r\n")
            let status = Int(lines.first?.split(separator: " ").dropFirst().first ?? "") ?? 0
            var headers: [String: String] = [:]
            for line in lines.dropFirst() {
                guard let colon = line.firstIndex(of: ":") else { continue }
                headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
            if (300..<400).contains(status), let location = headers["location"], let next = URL(string: location, relativeTo: url)?.absoluteURL {
                connection.cancel()
                return try await open(next, range: range, redirects: redirects + 1)
            }
            guard (200..<300).contains(status) else { throw Failure.badResponse }
            let chunked = headers["transfer-encoding"]?.lowercased().contains("chunked") == true
            let mime = headers["content-type"]?.split(separator: ";").first.map { String($0).trimmingCharacters(in: .whitespaces) }
            let contentLength = chunked ? nil : headers["content-length"].flatMap { Int($0) }
            let body = AsyncThrowingStream<[UInt8], any Error> { continuation in
                let task = Task {
                    var dechunker = chunked ? Dechunker() : nil
                    // Servers may keep the connection open despite "Connection: close": stop at Content-Length.
                    var remaining = contentLength
                    func emit(_ bytes: [UInt8]) {
                        var bytes = bytes
                        if let left = remaining {
                            if bytes.count > left { bytes = Array(bytes.prefix(left)) }
                            remaining = left - bytes.count
                        }
                        let out = dechunker?.feed(bytes) ?? bytes
                        if !out.isEmpty { continuation.yield(out) }
                    }
                    do {
                        if !rest.isEmpty { emit(rest) }
                        while !Task.isCancelled, remaining != 0, dechunker?.isFinished != true,
                              let more = try await connection.receive() {
                            if !more.isEmpty { emit(more) }
                        }
                        continuation.finish()
                    } catch { continuation.finish(throwing: error) }
                    connection.cancel()
                }
                continuation.onTermination = { _ in task.cancel(); connection.cancel() }
            }
            return Response(body: body, mimeType: mime)
        } catch {
            connection.cancel()
            throw error
        }
    }

    static func find(_ needle: [UInt8], in haystack: [UInt8]) -> Int? {
        guard haystack.count >= needle.count else { return nil }
        for index in 0...(haystack.count - needle.count) where haystack[index] == needle[0] {
            if Array(haystack[index..<(index + needle.count)]) == needle { return index }
        }
        return nil
    }

    /// Decodes `Transfer-Encoding: chunked`.
    struct Dechunker {
        private var pending = [UInt8]()
        private var remaining = 0
        private var needsSize = true
        private(set) var isFinished = false

        mutating func feed(_ bytes: [UInt8]) -> [UInt8] {
            pending += bytes
            var output = [UInt8]()
            while !isFinished {
                if needsSize {
                    guard let lineEnd = CaptionHTTP.find([13, 10], in: pending) else { break }
                    let sizeText = String(decoding: pending[..<lineEnd], as: UTF8.self).split(separator: ";").first ?? ""
                    pending.removeFirst(lineEnd + 2)
                    if sizeText.isEmpty { continue }
                    remaining = Int(sizeText.trimmingCharacters(in: .whitespaces), radix: 16) ?? 0
                    if remaining == 0 { isFinished = true; break }
                    needsSize = false
                } else {
                    let take = min(remaining, pending.count)
                    if take == 0 { break }
                    output += pending[..<take]
                    pending.removeFirst(take)
                    remaining -= take
                    if remaining == 0 { needsSize = true }
                }
            }
            return output
        }
    }
}
#endif
