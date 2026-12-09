import Foundation
import Testing
@testable import RecordingKit

/// Answers requests from a script and records what was sent.
final class StubTransport: RecordingTransport, @unchecked Sendable {
    struct Sent { var method: String; var path: String; var auth: String?; var json: [String: Any] }
    private let lock = NSLock()
    private var replies: [(Int, String)]
    private(set) var sent: [Sent] = []

    init(_ replies: [(Int, String)]) { self.replies = replies }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try lock.withLock {
            let json = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
            let url = request.url!.absoluteURL
            sent.append(Sent(method: request.httpMethod ?? "GET", path: url.path() + (url.query().map { "?\($0)" } ?? ""),
                             auth: request.value(forHTTPHeaderField: "Authorization"), json: json))
            guard !replies.isEmpty else { throw URLError(.notConnectedToInternet) }
            let (status, body) = replies.removeFirst()
            return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }
}

let session = """
{"token":"asbu_abc.sig","expires":"2099-01-01T00:00:00.000Z","user_id":"apple:1","test_install":true,
 "account_token":"5D0C7B2E-1F3A-4B5C-9D8E-0A1B2C3D4E5F",
 "balance":{"user_id":"apple:1","bought_minutes":180,"used_minutes":30.5,"remaining_minutes":149.5,"account_token":"5D0C7B2E-1F3A-4B5C-9D8E-0A1B2C3D4E5F"}}
"""
let recording = """
{"id":"01JF","user_id":"apple:1","station":{"id":"st-1","name":"Kyma FM"},"title":"Night show","type":"timed","schedule_id":null,
 "start":"2026-12-12T19:00:00.000Z","end":"2026-12-12T21:00:00.000Z","status":"ready","recorded_seconds":7194,"recorded_minutes":119.9,
 "stopped_because":null,"playback_url":"https://dashboard.asbroadcast.co.uk/v1/app/play/01JF.x.y","playback_expires":"2099-01-01T00:00:00.000Z",
 "expires":"2099-02-01T00:00:00.000Z"}
"""
let station = RecordingStation(id: "st-1", name: "Kyma FM", streamURL: URL(string: "https://example.com/live.mp3")!)

func client(_ stub: StubTransport, jws: String = "header.payload.sig") -> RecordingClient {
    RecordingClient(baseURL: URL(string: "https://rec.test")!, transport: stub, appTransaction: { jws })
}

@Suite struct RecordingClientTests {
    @Test func signsInWithTheAppTransactionThenUsesTheToken() async throws {
        let stub = StubTransport([(200, session), (200, #"{"user_id":"apple:1","bought_minutes":180,"used_minutes":30.5,"remaining_minutes":149.5}"#)])
        let c = client(stub)
        let balance = try await c.balance()
        #expect(balance.remainingMinutes == 149.5)
        #expect(stub.sent.count == 2)
        #expect(stub.sent[0].path == "/v1/app/session")
        #expect(stub.sent[0].auth == nil)
        #expect(stub.sent[0].json["app_transaction"] as? String == "header.payload.sig")
        #expect(stub.sent[1].path == "/v1/app/users/me/balance")
        #expect(stub.sent[1].auth == "Bearer asbu_abc.sig")
        #expect(await c.accountToken == UUID(uuidString: "5D0C7B2E-1F3A-4B5C-9D8E-0A1B2C3D4E5F"))
        #expect(await c.isTestInstall)
    }

    @Test func signsInAgainOnceWhenTheTokenIsRefused() async throws {
        let stub = StubTransport([(200, session), (401, #"{"error":{"code":"session_expired","message":"Sign in again"}}"#),
                                  (200, session), (200, recording)])
        let r = try await client(stub).recording(id: "01JF")
        #expect(r.title == "Night show")
        #expect(stub.sent.map(\.path) == ["/v1/app/session", "/v1/app/recordings/01JF", "/v1/app/session", "/v1/app/recordings/01JF"])
    }

    @Test func outOfMinutesIsItsOwnError() async throws {
        let stub = StubTransport([(200, session), (402, #"{"error":{"code":"out_of_minutes","message":"No minutes left"}}"#)])
        await #expect(throws: RecordingError.outOfMinutes) {
            _ = try await client(stub).recordNow(station: station, maxMinutes: 60, title: nil)
        }
    }

    @Test func anAppNotSetUpIsNotAvailable() async throws {
        let stub = StubTransport([(403, #"{"error":{"code":"test_app","message":"Test installs are not accepted"}}"#)])
        await #expect(throws: RecordingError.notAvailable("Test installs are not accepted")) {
            _ = try await client(stub).balance()
        }
    }

    @Test func noConnectionIsOffline() async throws {
        await #expect(throws: RecordingError.offline) { _ = try await client(StubTransport([])).balance() }
    }

    @Test func bookingSendsTheStationTimesAndARetrySafeReference() async throws {
        let stub = StubTransport([(200, session), (201, recording)])
        let start = Date(timeIntervalSince1970: 1_765_566_000)
        _ = try await client(stub).book(station: station, start: start, end: start.addingTimeInterval(7200), title: "Night show", clientRef: "ref-1")
        let body = stub.sent[1].json
        #expect(stub.sent[1].method == "POST")
        #expect((body["station"] as? [String: Any])?["stream_url"] as? String == "https://example.com/live.mp3")
        #expect((body["start"] as? NSNumber)?.int64Value == 1_765_566_000_000)
        #expect((body["end"] as? NSNumber)?.int64Value == 1_765_573_200_000)
        #expect(body["client_ref"] as? String == "ref-1")
        #expect(body["user_id"] == nil, "the server knows who the token belongs to")
    }

    @Test func decodesARecording() throws {
        let r = try APIJSON.decoder.decode(Recording.self, from: Data(recording.utf8))
        #expect(r.status == .ready)
        #expect(r.kind == .timed)
        #expect(r.recordedSeconds == 7194)
        #expect(r.isPlayable(at: Date()))
        #expect(!r.isActive)
        #expect(r.end.timeIntervalSince(r.start) == 7200)
    }

    @Test func unknownStatusesDoNotBreakDecoding() throws {
        let json = recording.replacingOccurrences(of: #""status":"ready""#, with: #""status":"archived""#)
        let r = try APIJSON.decoder.decode(Recording.self, from: Data(json.utf8))
        #expect(r.status == .unknown)
        #expect(!r.isPlayable())
    }

    @Test func pagesByStartTime() async throws {
        let stub = StubTransport([(200, session), (200, #"{"user_id":"apple:1","recordings":[\#(recording)],"next_before":"2026-12-12T19:00:00.000Z"}"#)])
        let page = try await client(stub).recordings(before: Date(timeIntervalSince1970: 1_765_566_000))
        #expect(page.items.count == 1)
        #expect(page.nextBefore != nil)
        #expect(stub.sent[1].path.hasPrefix("/v1/app/users/me/recordings?limit=50&before=2025-12-12T19:00:00"))
    }

    @Test func weekdaysMapToTheAPIsDayNames() {
        #expect(RecordingRepeat.dayName(weekday: 1) == "sun")
        #expect(RecordingRepeat.dayName(weekday: 2) == "mon")
        #expect(RecordingRepeat.dayName(weekday: 7) == "sat")
        #expect(RecordingRepeat.dayName(weekday: 8) == nil)
    }
}
