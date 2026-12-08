import Foundation
import Network
@testable import StreamKit

/// A tiny HTTP radio server on 127.0.0.1 for tests, so stream tests never depend on a live station.
///
/// Paths:
/// - `/mp3`, `/aac`: an endless loop of a short tone, with ICY metadata every `metaInterval` bytes when the client
///   asks for it (`Icy-MetaData: 1`). The title changes every loop: "Test Artist - Song 1", "Song 2"…
/// - `/drop`: plays about one second of MP3, then closes the connection (a dropped stream). Later requests to
///   `/drop` behave like `/mp3`, so a reconnect succeeds.
/// - `/playlist.pls`: a PLS file pointing at `/mp3`.
/// - anything else: 404.
final class TestStreamServer: @unchecked Sendable {
    let mp3: Data
    let aac: Data
    let metaInterval = 8_192
    private let listener: NWListener
    private let queue = DispatchQueue(label: "TestStreamServer")
    private let lock = NSLock()
    private var _icyRequested = false
    private var _requestPaths: [String] = []
    private var dropServed = false
    private var connections: [NWConnection] = []

    var icyRequested: Bool { lock.withLock { _icyRequested } }
    var requestPaths: [String] { lock.withLock { _requestPaths } }
    private(set) var port: UInt16 = 0

    init() throws {
        func load(_ name: String, _ ext: String) throws -> Data {
            guard let url = Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures") else {
                throw CocoaError(.fileNoSuchFile)
            }
            return try Data(contentsOf: url)
        }
        mp3 = try load("tone", "mp3")
        aac = try load("tone", "aac")
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: params)
    }

    func start() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            let resumed = LockedFlag()
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    self?.port = self?.listener.port?.rawValue ?? 0
                    if resumed.set() { continuation.resume() }
                case .failed(let error):
                    if resumed.set() { continuation.resume(throwing: error) }
                default: break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
            listener.start(queue: queue)
        }
    }

    func stop() {
        listener.cancel()
        lock.withLock { connections.forEach { $0.cancel() }; connections.removeAll() }
    }

    func url(_ path: String) -> URL { URL(string: "http://127.0.0.1:\(port)\(path)")! }

    private func accept(_ connection: NWConnection) {
        lock.withLock { connections.append(connection) }
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            guard let self, let data, let request = String(data: data, encoding: .utf8) else { connection.cancel(); return }
            let firstLine = request.components(separatedBy: "\r\n").first ?? ""
            let path = firstLine.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
            let wantsICY = request.lowercased().contains("icy-metadata: 1")
            let isDrop: Bool = self.lock.withLock {
                self._requestPaths.append(path)
                if wantsICY { self._icyRequested = true }
                if path == "/drop", !self.dropServed { self.dropServed = true; return true }
                return false
            }
            switch path {
            case "/mp3", "/drop":
                self.stream(self.mp3, type: "audio/mpeg", icy: wantsICY, limit: isDrop ? 8_000 : nil, on: connection)
            case "/aac":
                self.stream(self.aac, type: "audio/aac", icy: wantsICY, limit: nil, on: connection)
            case "/playlist.pls":
                let body = "[playlist]\nNumberOfEntries=1\nFile1=\(self.url("/mp3").absoluteString)\nTitle1=Test FM\nLength1=-1\nVersion=2\n"
                self.send("HTTP/1.1 200 OK\r\nContent-Type: audio/x-scpls\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)", on: connection, close: true)
            default:
                self.send("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", on: connection, close: true)
            }
        }
    }

    private func send(_ text: String, on connection: NWConnection, close: Bool) {
        connection.send(content: Data(text.utf8), completion: .contentProcessed { _ in if close { connection.cancel() } })
    }

    /// Streams `audio` in a loop at roughly real time (first two seconds as fast as possible).
    private func stream(_ audio: Data, type: String, icy: Bool, limit: Int?, on connection: NWConnection) {
        var header = "HTTP/1.1 200 OK\r\nContent-Type: \(type)\r\nicy-name: Glass Radio Test FM\r\nicy-br: 64\r\nCache-Control: no-cache\r\nConnection: close\r\n"
        if icy { header += "icy-metaint: \(metaInterval)\r\n" }
        header += "\r\n"
        connection.send(content: Data(header.utf8), completion: .contentProcessed { _ in })

        let interval = metaInterval
        Task.detached { [weak self] in
            var sent = 0
            var sinceMeta = 0
            var loop = 1
            var offset = 0
            let chunkSize = 2_048
            while let self, connection.state == .ready || connection.state == .preparing || sent == 0 {
                if let limit, sent >= limit { connection.cancel(); return }
                var chunk = Data()
                var remaining = chunkSize
                while remaining > 0 {
                    let fromAudio = min(remaining, audio.count - offset, icy ? interval - sinceMeta : Int.max)
                    chunk.append(audio[offset..<(offset + fromAudio)])
                    offset += fromAudio; sinceMeta += fromAudio; remaining -= fromAudio
                    if offset >= audio.count { offset = 0; loop += 1 }
                    if icy, sinceMeta == interval {
                        chunk.append(ICYDemuxer.block(for: "StreamTitle='Test Artist - Song \(loop)';StreamUrl='';"))
                        sinceMeta = 0
                    }
                }
                let ok = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
                    connection.send(content: chunk, completion: .contentProcessed { error in c.resume(returning: error == nil) })
                }
                if !ok { return }
                sent += chunk.count
                _ = self
                // 64 kbit/s ≈ 8 kB/s; send the first 16 kB at once so playback starts quickly.
                if sent > 16_384 { try? await Task.sleep(for: .milliseconds(200)) }
            }
        }
    }
}

final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    /// Sets the flag; returns true only the first time.
    func set() -> Bool { lock.withLock { defer { value = true }; return !value } }
}
