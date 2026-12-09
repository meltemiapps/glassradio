import Foundation

/// The station sent with a booking. AsBroadcast records it from `streamURL`; `id` is Radio Browser's station UUID.
public struct RecordingStation: Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var streamURL: URL

    public init(id: String, name: String, streamURL: URL) {
        self.id = id; self.name = name; self.streamURL = streamURL
    }

    enum CodingKeys: String, CodingKey { case id, name, streamURL = "stream_url" }
}

/// A recording: booked, on now, or finished.
public struct Recording: Decodable, Identifiable, Hashable, Sendable {
    public enum Status: String, Decodable, Sendable {
        case scheduled, recording, processing, ready, partial, failed, skipped
        case unknown
        public init(from decoder: Decoder) throws {
            self = Status(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
        }
    }
    public enum Kind: String, Decodable, Sendable {
        case timed, recordNow = "record_now", repeating = "repeat", unknown
        public init(from decoder: Decoder) throws {
            self = Kind(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
        }
    }
    public struct StationRef: Decodable, Hashable, Sendable {
        public var id: String
        public var name: String?
    }

    public var id: String
    public var station: StationRef
    public var title: String?
    public var kind: Kind
    public var scheduleID: String?
    public var start: Date
    public var end: Date
    public var status: Status
    public var recordedSeconds: Int?
    /// Why it ended early: "out_of_minutes" or "stopped".
    public var stoppedBecause: String?
    /// A plain HTTPS link to one AAC file, valid until `playbackExpires`. Fetch the recording again for a fresh one.
    public var playbackURL: URL?
    public var playbackExpires: Date?
    /// When AsBroadcast deletes the recording and its audio.
    public var expires: Date?

    enum CodingKeys: String, CodingKey {
        case id, station, title, kind = "type", scheduleID = "schedule_id", start, end, status
        case recordedSeconds = "recorded_seconds", stoppedBecause = "stopped_because"
        case playbackURL = "playback_url", playbackExpires = "playback_expires", expires
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        station = try c.decode(StationRef.self, forKey: .station)
        title = try c.decodeIfPresent(String.self, forKey: .title)
        kind = try c.decodeIfPresent(Kind.self, forKey: .kind) ?? .unknown
        scheduleID = try c.decodeIfPresent(String.self, forKey: .scheduleID)
        start = try c.decode(Date.self, forKey: .start)
        end = try c.decode(Date.self, forKey: .end)
        status = try c.decodeIfPresent(Status.self, forKey: .status) ?? .unknown
        recordedSeconds = try c.decodeIfPresent(Double.self, forKey: .recordedSeconds).map { Int($0) }
        stoppedBecause = try c.decodeIfPresent(String.self, forKey: .stoppedBecause)
        playbackURL = try? c.decodeIfPresent(URL.self, forKey: .playbackURL)
        playbackExpires = try c.decodeIfPresent(Date.self, forKey: .playbackExpires)
        expires = try c.decodeIfPresent(Date.self, forKey: .expires)
    }

    /// Can be played now (and the link has not run out).
    public func isPlayable(at now: Date = Date()) -> Bool {
        guard playbackURL != nil, status == .ready || status == .partial else { return false }
        return (playbackExpires ?? .distantFuture) > now.addingTimeInterval(60)
    }

    /// Not finished yet: it can be stopped (if on now) or cancelled.
    public var isActive: Bool { status == .scheduled || status == .recording }
}

/// A weekly repeat: the same time on chosen days, in a time zone.
public struct RecordingRepeat: Decodable, Identifiable, Hashable, Sendable {
    public var id: String
    public var station: Recording.StationRef
    public var title: String?
    /// "mon" … "sun".
    public var days: [String]
    /// "HH:mm", local time in `timeZone`.
    public var startTime: String
    public var durationMinutes: Int
    public var timeZone: String

    enum CodingKeys: String, CodingKey {
        case id, station, title, days, startTime = "start_time", durationMinutes = "duration_minutes", timeZone = "timezone"
    }

    /// Calendar weekday (1 = Sunday … 7 = Saturday) → the API's day name.
    public static func dayName(weekday: Int) -> String? {
        let names = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
        return (1...7).contains(weekday) ? names[weekday - 1] : nil
    }
}

/// Minutes bought, used and left.
public struct MinutesBalance: Decodable, Hashable, Sendable {
    public var boughtMinutes: Double
    public var usedMinutes: Double
    public var remainingMinutes: Double
    /// The UUID to set as StoreKit's `appAccountToken`, so a purchase can only be credited to this listener.
    public var accountToken: UUID?

    enum CodingKeys: String, CodingKey {
        case boughtMinutes = "bought_minutes", usedMinutes = "used_minutes", remainingMinutes = "remaining_minutes"
        case accountToken = "account_token"
    }

    public init(boughtMinutes: Double = 0, usedMinutes: Double = 0, remainingMinutes: Double = 0, accountToken: UUID? = nil) {
        self.boughtMinutes = boughtMinutes; self.usedMinutes = usedMinutes
        self.remainingMinutes = remainingMinutes; self.accountToken = accountToken
    }
}

/// A purchase AsBroadcast checked with Apple.
public struct CreditedPurchase: Decodable, Hashable, Sendable {
    public var productID: String
    public var orderID: String
    public var minutes: Int
    public var isTestPurchase: Bool

    enum CodingKeys: String, CodingKey {
        case productID = "product_id", orderID = "order_id", minutes, isTestPurchase = "test_purchase"
    }
}

/// What went wrong, in terms the app can act on.
public enum RecordingError: Error, Equatable, Sendable {
    /// The listener has no minutes left (HTTP 402).
    case outOfMinutes
    /// AsBroadcast has not set this app up, or this install can't sign in (a build from Xcode).
    case notAvailable(String)
    /// The request was refused or failed: the server's code and plain-language message.
    case server(status: Int, code: String, message: String)
    /// No connection, or the server could not be reached.
    case offline
    /// The reply was not what we expected.
    case badReply
}

struct SessionReply: Decodable, Sendable {
    var token: String
    var expires: Date
    var userID: String
    var testInstall: Bool
    var accountToken: UUID
    var balance: MinutesBalance

    enum CodingKeys: String, CodingKey {
        case token, expires, userID = "user_id", testInstall = "test_install", accountToken = "account_token", balance
    }
}

struct ErrorReply: Decodable {
    struct Body: Decodable { var code: String; var message: String? }
    var error: Body
}

struct RecordingsPage: Decodable {
    var recordings: [Recording]
    var nextBefore: Date?
    enum CodingKeys: String, CodingKey { case recordings, nextBefore = "next_before" }
}

struct RepeatsPage: Decodable { var schedules: [RecordingRepeat] }

struct PurchaseReply: Decodable { var purchase: CreditedPurchase; var balance: MinutesBalance }

enum APIJSON {
    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let s = try decoder.singleValueContainer().decode(String.self)
            if let date = try? Date(s, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) { return date }
            if let date = try? Date(s, strategy: .iso8601) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not an ISO 8601 date: \(s)"))
        }
        return d
    }()

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .millisecondsSince1970
        e.outputFormatting = [.sortedKeys]
        return e
    }()
}
