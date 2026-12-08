import Foundation
import Testing
@testable import StreamKit

@Suite("ICY metadata")
struct ICYTests {
    @Test func parsesArtistAndTitle() throws {
        let track = try #require(ICYMetadata.track(from: "StreamTitle='Nefeli Kyma - Ta Kymata';StreamUrl='';"))
        #expect(track.artist == "Nefeli Kyma")
        #expect(track.title == "Ta Kymata")
        #expect(track.displayText == "Nefeli Kyma – Ta Kymata")
    }

    @Test func keepsQuotesAndSemicolonsInsideTitles() throws {
        let track = try #require(ICYMetadata.track(from: "StreamTitle='Los Ñandúes - Don't Stop; Live';StreamUrl='https://x.invalid/a';"))
        #expect(track.artist == "Los Ñandúes")
        #expect(track.title == "Don't Stop; Live")
        #expect(ICYMetadata.fields("StreamTitle='A - B';StreamUrl='https://x.invalid/a';")["StreamUrl"] == "https://x.invalid/a")
    }

    @Test func titleWithoutArtistAndOtherSeparators() throws {
        #expect(ICYMetadata.track(from: "StreamTitle='Morning Show with Eleni';")?.artist == nil)
        #expect(ICYMetadata.track(from: "StreamTitle='Morning Show with Eleni';")?.title == "Morning Show with Eleni")
        #expect(ICYMetadata.track(fromTitle: "Banda Azul – Cielo")?.artist == "Banda Azul")
        #expect(ICYMetadata.track(fromTitle: "Banda Azul | Cielo")?.title == "Cielo")
        #expect(ICYMetadata.track(fromTitle: " - Only Title")?.title == "Only Title")
    }

    @Test func ignoresEmptyAndPlaceholderTitles() {
        #expect(ICYMetadata.track(from: "StreamTitle='';") == nil)
        #expect(ICYMetadata.track(from: "StreamTitle=' - ';") == nil)
        #expect(ICYMetadata.track(from: "StreamTitle='Unknown';") == nil)
        #expect(ICYMetadata.track(from: "StreamUrl='https://x.invalid';") == nil)
    }

    @Test func decodesUTF8AndLatin1Blocks() {
        let utf8 = Data("StreamTitle='Ελένη - Καλημέρα';".utf8) + Data(count: 5)
        #expect(ICYMetadata.string(from: utf8) == "StreamTitle='Ελένη - Καλημέρα';")
        let latin1 = Data([0x53, 0x74, 0x72, 0x65, 0x61, 0x6D, 0x54, 0x69, 0x74, 0x6C, 0x65, 0x3D, 0x27, 0x4E, 0x69, 0xF1, 0x6F, 0x27, 0x3B])
        #expect(ICYMetadata.string(from: latin1) == "StreamTitle='Niño';")
    }

    @Test func demuxerSplitsAudioAndMetadataAcrossChunks() {
        let interval = 100
        var stream = Data()
        var expectedAudio = Data()
        for i in 0..<5 {
            let audio = Data((0..<interval).map { UInt8(($0 + i) % 251) })
            expectedAudio.append(audio)
            stream.append(audio)
            stream.append(i == 2 ? Data([0]) : ICYDemuxer.block(for: "StreamTitle='Artist - Song \(i)';"))
        }
        for chunkSize in [1, 7, 64, 100, 101, 4096] {
            var demuxer = ICYDemuxer(metaInterval: interval)
            var audio = Data(); var titles: [String] = []
            var index = 0
            while index < stream.count {
                let end = min(stream.count, index + chunkSize)
                let (a, m) = demuxer.consume(stream.subdata(in: index..<end))
                audio.append(a); titles += m
                index = end
            }
            #expect(audio == expectedAudio, "chunk size \(chunkSize)")
            #expect(titles.compactMap { ICYMetadata.track(from: $0)?.title } == ["Song 0", "Song 1", "Song 3", "Song 4"], "chunk size \(chunkSize)")
        }
    }

    @Test func metadataBlockIsPaddedToSixteen() {
        let block = ICYDemuxer.block(for: "StreamTitle='A';")
        #expect(block.count == 1 + 16 * Int(block[0]))
        #expect(block.count == 17)
    }
}

@Suite("Reconnect and playlists")
struct PolicyTests {
    @Test func backoffDoublesThenCapsThenGivesUp() {
        let policy = ReconnectPolicy(maxAttempts: 8, baseDelay: 1, maxDelay: 30, jitter: 0)
        let delays = (1...8).compactMap { policy.delay(forAttempt: $0) }
        #expect(delays == [1, 2, 4, 8, 16, 30, 30, 30])
        #expect(policy.delay(forAttempt: 9) == nil)
        #expect(policy.delay(forAttempt: 0) == nil)
    }

    @Test func jitterStaysWithinBounds() {
        let policy = ReconnectPolicy(jitter: 0.2)
        for attempt in 1...8 {
            let low = policy.delay(forAttempt: attempt, random: 0) ?? 0
            let high = policy.delay(forAttempt: attempt, random: 1) ?? 0
            #expect(low <= high)
            #expect(high <= 30)
            #expect(low >= 0.1)
        }
    }

    @Test func findsStreamsInPlaylists() {
        let pls = "[playlist]\nNumberOfEntries=2\nFile1=http://a.invalid:8000/live\nTitle1=A\nFile2=http://b.invalid/live\n"
        #expect(StreamResolver.firstStream(in: pls)?.absoluteString == "http://a.invalid:8000/live")
        let m3u = "#EXTM3U\n#EXTINF:-1,Test\n\nhttps://c.invalid/stream.aac\n"
        #expect(StreamResolver.firstStream(in: m3u)?.absoluteString == "https://c.invalid/stream.aac")
        #expect(StreamResolver.firstStream(in: "<html>nope</html>") == nil)
    }
}

/// Plays from the local test server. Serialised: one AVPlayer at a time.
@Suite("Streaming (local test server)", .serialized)
@MainActor
struct StreamingTests {
    func waitUntil(_ timeout: Duration = .seconds(20), _ condition: () -> Bool) async -> Bool {
        let clock = ContinuousClock(), deadline = clock.now + timeout
        while clock.now < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return condition()
    }

    @Test func playsMP3WithICYTitles() async throws {
        let server = try TestStreamServer()
        try await server.start()
        defer { server.stop() }
        let player = RadioPlayer(registerRemoteCommands: false)
        player.isMuted = true
        player.play(PlayableStation(id: "t1", name: "Test FM", streamURL: server.url("/mp3")))
        #expect(await waitUntil { player.state == .playing }, "state was \(player.state)")
        #expect(server.icyRequested, "AVPlayer asks for ICY metadata")
        #expect(await waitUntil { player.track != nil }, "a title arrives")
        #expect(player.track?.artist == "Test Artist")
        #expect(player.track?.title.hasPrefix("Song ") == true)
        player.pause()
        #expect(player.state == .paused)
        player.resume()
        #expect(await waitUntil { player.state == .playing })
        player.stop()
        #expect(player.state == .idle)
        #expect(player.station == nil)
    }

    @Test func playsAAC() async throws {
        let server = try TestStreamServer()
        try await server.start()
        defer { server.stop() }
        let player = RadioPlayer(registerRemoteCommands: false)
        player.isMuted = true
        player.play(PlayableStation(id: "t2", name: "Test AAC", streamURL: server.url("/aac")))
        #expect(await waitUntil { player.state == .playing }, "state was \(player.state)")
        player.stop()
    }

    @Test func followsPLSPlaylists() async throws {
        let server = try TestStreamServer()
        try await server.start()
        defer { server.stop() }
        let player = RadioPlayer(registerRemoteCommands: false)
        player.isMuted = true
        player.play(PlayableStation(id: "t3", name: "Test PLS", streamURL: server.url("/playlist.pls")))
        #expect(await waitUntil { player.state == .playing }, "state was \(player.state)")
        #expect(server.requestPaths.prefix(2) == ["/playlist.pls", "/mp3"])
        player.stop()
    }

    @Test func reconnectsAfterADrop() async throws {
        let server = try TestStreamServer()
        try await server.start()
        defer { server.stop() }
        let player = RadioPlayer(registerRemoteCommands: false)
        player.isMuted = true
        player.reconnectPolicy = ReconnectPolicy(maxAttempts: 5, baseDelay: 0.2, maxDelay: 1, jitter: 0)
        player.play(PlayableStation(id: "t4", name: "Test Drop", streamURL: server.url("/drop")))
        #expect(await waitUntil(.seconds(40)) { server.requestPaths.filter { $0 == "/drop" }.count >= 2 && player.state == .playing },
                "reconnected; state \(player.state), requests \(server.requestPaths)")
        player.stop()
    }

    @Test func givesUpOnAMissingStream() async throws {
        let server = try TestStreamServer()
        try await server.start()
        defer { server.stop() }
        let player = RadioPlayer(registerRemoteCommands: false)
        player.isMuted = true
        player.reconnectPolicy = ReconnectPolicy(maxAttempts: 2, baseDelay: 0.1, maxDelay: 0.2, jitter: 0)
        player.play(PlayableStation(id: "t5", name: "Missing", streamURL: server.url("/missing")))
        #expect(await waitUntil(.seconds(30)) {
            if case .failed = player.state { return true } else { return false }
        }, "state was \(player.state)")
        player.stop()
    }

    @Test func sleepTimerCanBeSetAndCancelled() async throws {
        let player = RadioPlayer(registerRemoteCommands: false)
        player.setSleepTimer(minutes: 15)
        let end = try #require(player.sleepTimerEndsAt)
        #expect(abs(end.timeIntervalSinceNow - 900) < 5)
        player.setSleepTimer(minutes: nil)
        #expect(player.sleepTimerEndsAt == nil)
    }
}

@Suite("On-demand shows", .serialized)
@MainActor
struct OnDemandTests {
    @Test func pausesInPlaceAndSeeks() async throws {
        let file = try #require(Bundle.module.url(forResource: "tone", withExtension: "mp3", subdirectory: "Fixtures"))
        let player = RadioPlayer(registerRemoteCommands: false)
        player.isMuted = true
        player.play(PlayableStation(id: "ep", name: "Episode", streamURL: file, isOnDemand: true))
        let clock = ContinuousClock(), deadline = clock.now + .seconds(15)
        while clock.now < deadline, !(player.state == .playing && player.duration > 0) { try await Task.sleep(for: .milliseconds(100)) }
        #expect(player.state == .playing)
        #expect(player.duration > 5)
        player.pause()
        #expect(player.state == .paused)
        player.seek(to: 3)
        #expect(abs(player.position - 3) < 0.6)
        player.stop()
    }
}
