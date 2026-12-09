import Foundation

/// Sends a request and returns the reply. `URLSession` in the app; a stub in tests.
public protocol RecordingTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

extension URLSession: RecordingTransport {
    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }

    /// No cookies, no cache, no stored credentials: AsBroadcast learns only what each request carries.
    public static func recordingSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = 30
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }
}

/// AsBroadcast's app API, signed in as this listener.
///
/// There is no account and no API key in the app. The listener is identified by Apple's signed App Transaction for
/// this install (`signIn` asks `appTransaction` for it): AsBroadcast checks Apple's signature and returns a token that
/// reaches only this listener's recordings and minutes. The token is kept in memory only, and renewed by signing in
/// again when it runs out.
public actor RecordingClient {
    public static let productionURL = URL(string: "https://dashboard.asbroadcast.co.uk")!

    private let baseURL: URL
    private let transport: any RecordingTransport
    private let appTransaction: @Sendable () async throws -> String
    private var token: String?
    private var tokenExpires: Date = .distantPast
    private var signingIn: Task<SessionReply, Error>?

    /// The UUID for StoreKit's `appAccountToken`, known after the first sign-in.
    public private(set) var accountToken: UUID?
    /// This install is a TestFlight / sandbox build (purchases are test purchases).
    public private(set) var isTestInstall = false

    /// - Parameter appTransaction: returns `AppTransaction.shared`'s `jwsRepresentation`.
    public init(baseURL: URL = RecordingClient.productionURL, transport: any RecordingTransport = URLSession.recordingSession(),
                appTransaction: @escaping @Sendable () async throws -> String) {
        self.baseURL = baseURL
        self.transport = transport
        self.appTransaction = appTransaction
    }

    // MARK: Session

    /// Signs in (or reuses a token with more than five minutes left) and returns the balance from the sign-in.
    @discardableResult
    public func signIn(force: Bool = false) async throws(RecordingError) -> MinutesBalance? {
        if !force, token != nil, tokenExpires > Date().addingTimeInterval(300) { return nil }
        if let pending = signingIn {
            do { return try await pending.value.balance } catch { throw Self.mapped(error) }
        }
        let task = Task { () throws -> SessionReply in
            let jws: String
            do { jws = try await self.appTransaction() } catch {
                throw RecordingError.notAvailable(String(describing: error))
            }
            let body = try JSONSerialization.data(withJSONObject: ["platform": "apple", "app_transaction": jws])
            let data = try await self.perform("POST", "/v1/app/session", body: body, authorised: false)
            return try Self.decode(SessionReply.self, data)
        }
        signingIn = task
        defer { signingIn = nil }
        do {
            let reply = try await task.value
            token = reply.token
            tokenExpires = reply.expires
            accountToken = reply.accountToken
            isTestInstall = reply.testInstall
            var balance = reply.balance
            balance.accountToken = reply.accountToken
            return balance
        } catch {
            throw Self.mapped(error)
        }
    }

    /// Forgets the token (for example after the listener erases their recordings).
    public func signOut() {
        token = nil
        tokenExpires = .distantPast
        accountToken = nil
    }

    // MARK: Minutes

    public func balance() async throws(RecordingError) -> MinutesBalance {
        try await call(MinutesBalance.self, "GET", "/v1/app/users/me/balance")
    }

    /// Sends a StoreKit transaction (`VerificationResult.jwsRepresentation`) to be checked with Apple and credited.
    /// Sending the same one again credits nothing more.
    public func submitPurchase(signedTransaction: String) async throws(RecordingError) -> (CreditedPurchase, MinutesBalance) {
        let reply = try await call(PurchaseReply.self, "POST", "/v1/app/users/me/purchases",
                                   json: ["platform": "apple", "signed_transaction": signedTransaction])
        return (reply.purchase, reply.balance)
    }

    // MARK: Recordings

    /// Newest first. Pass the last page's `nextBefore` to load more.
    public func recordings(before: Date? = nil, limit: Int = 50) async throws(RecordingError) -> (items: [Recording], nextBefore: Date?) {
        var path = "/v1/app/users/me/recordings?limit=\(max(1, min(limit, 100)))"
        if let before {
            let iso = before.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
            path += "&before=\(iso.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-.:"))) ?? iso)"
        }
        let page = try await call(RecordingsPage.self, "GET", path)
        return (page.recordings, page.nextBefore)
    }

    public func recording(id: String) async throws(RecordingError) -> Recording {
        try await call(Recording.self, "GET", "/v1/app/recordings/\(Self.pathSafe(id))")
    }

    /// Books a recording between two times (at most 6 hours, at most 90 days ahead). A `clientRef` makes a retry safe.
    public func book(station: RecordingStation, start: Date, end: Date, title: String?,
                     clientRef: String = UUID().uuidString) async throws(RecordingError) -> Recording {
        var body: [String: Any] = ["station": Self.stationJSON(station), "start": Self.millis(start), "end": Self.millis(end),
                                   "client_ref": clientRef]
        if let title, !title.isEmpty { body["title"] = title }
        return try await call(Recording.self, "POST", "/v1/app/recordings", json: body)
    }

    /// Records from now for up to `maxMinutes` (1–360), or until the minutes run out.
    public func recordNow(station: RecordingStation, maxMinutes: Int, title: String?,
                          clientRef: String = UUID().uuidString) async throws(RecordingError) -> Recording {
        var body: [String: Any] = ["station": Self.stationJSON(station), "now": true,
                                   "max_minutes": max(1, min(maxMinutes, 360)), "client_ref": clientRef]
        if let title, !title.isEmpty { body["title"] = title }
        return try await call(Recording.self, "POST", "/v1/app/recordings", json: body)
    }

    /// Ends a recording that is on now.
    public func stop(id: String) async throws(RecordingError) -> Recording {
        try await call(Recording.self, "POST", "/v1/app/recordings/\(Self.pathSafe(id))/stop", json: [:])
    }

    /// Cancels one not started yet, or removes one from the list (minutes already recorded still count).
    public func delete(id: String) async throws(RecordingError) {
        _ = try await raw("DELETE", "/v1/app/recordings/\(Self.pathSafe(id))")
    }

    // MARK: Weekly repeats

    public func repeats() async throws(RecordingError) -> [RecordingRepeat] {
        try await call(RepeatsPage.self, "GET", "/v1/app/users/me/schedules").schedules
    }

    /// Records the same time every week on `days` ("mon" … "sun"), `startTime` "HH:mm" in `timeZone`.
    public func addRepeat(station: RecordingStation, days: [String], startTime: String, durationMinutes: Int,
                          timeZone: String, title: String?) async throws(RecordingError) -> RecordingRepeat {
        var body: [String: Any] = ["station": Self.stationJSON(station), "days": days, "start_time": startTime,
                                   "duration_minutes": durationMinutes, "timezone": timeZone]
        if let title, !title.isEmpty { body["title"] = title }
        return try await call(RecordingRepeat.self, "POST", "/v1/app/schedules", json: body)
    }

    /// Stops a repeat: dates still to come are removed; anything recorded stays.
    public func deleteRepeat(id: String) async throws(RecordingError) {
        _ = try await raw("DELETE", "/v1/app/schedules/\(Self.pathSafe(id))")
    }

    // MARK: Erase

    /// Deletes everything AsBroadcast holds for this listener: recordings, repeats, minutes and usage.
    public func eraseEverything() async throws(RecordingError) {
        _ = try await raw("DELETE", "/v1/app/users/me")
        signOut()
    }

    // MARK: Plumbing

    private func call<T: Decodable>(_ type: T.Type, _ method: String, _ path: String,
                                    json: [String: Any]? = nil) async throws(RecordingError) -> T {
        let data = try await raw(method, path, json: json)
        do { return try Self.decode(T.self, data) } catch { throw Self.mapped(error) }
    }

    /// Signs in if needed, sends, and signs in again once if the token was refused.
    private func raw(_ method: String, _ path: String, json: [String: Any]? = nil) async throws(RecordingError) -> Data {
        let body: Data?
        do { body = try json.map { try JSONSerialization.data(withJSONObject: $0) } } catch { throw .badReply }
        try await signIn()
        do {
            return try await perform(method, path, body: body, authorised: true)
        } catch RecordingError.server(let status, _, _) where status == 401 {
            try await signIn(force: true)
            do { return try await perform(method, path, body: body, authorised: true) } catch { throw Self.mapped(error) }
        } catch {
            throw Self.mapped(error)
        }
    }

    private func perform(_ method: String, _ path: String, body: Data?, authorised: Bool) async throws -> Data {
        guard let url = URL(string: path, relativeTo: baseURL)?.absoluteURL else { throw RecordingError.badReply }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if authorised, let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let data: Data, response: HTTPURLResponse
        do { (data, response) = try await transport.send(request) } catch { throw RecordingError.offline }
        guard (200..<300).contains(response.statusCode) else { throw Self.failure(response.statusCode, data) }
        return data
    }

    static func failure(_ status: Int, _ data: Data) -> RecordingError {
        let body = try? APIJSON.decoder.decode(ErrorReply.self, from: data).error
        let code = body?.code ?? "http_\(status)"
        if status == 402 || code == "out_of_minutes" { return .outOfMinutes }
        if ["unknown_app", "test_app", "invalid_app_transaction"].contains(code) {
            return .notAvailable(body?.message ?? code)
        }
        return .server(status: status, code: code, message: body?.message ?? "")
    }

    static func mapped(_ error: any Error) -> RecordingError {
        if let e = error as? RecordingError { return e }
        if error is DecodingError { return .badReply }
        return .offline
    }

    static func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        try APIJSON.decoder.decode(T.self, from: data)
    }

    static func stationJSON(_ s: RecordingStation) -> [String: Any] {
        ["id": s.id, "name": String(s.name.prefix(255)), "stream_url": s.streamURL.absoluteString]
    }

    static func millis(_ d: Date) -> Int64 { Int64((d.timeIntervalSince1970 * 1000).rounded()) }

    static func pathSafe(_ id: String) -> String {
        id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
    }
}
