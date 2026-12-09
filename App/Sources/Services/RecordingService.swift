import Foundation
import Observation
import StoreKit
import RadioBrowserKit
import RecordingKit

/// Minute packs sold in the App Store. AsBroadcast credits the same minutes on its side (set up there per product ID).
enum MinutePack: String, CaseIterable {
    case hours3 = "com.meltemiapps.glassradio.rec.3h"
    case hours10 = "com.meltemiapps.glassradio.rec.10h"
    case hours30 = "com.meltemiapps.glassradio.rec.30h"

    var hours: Int {
        switch self {
        case .hours3: 3
        case .hours10: 10
        case .hours30: 30
        }
    }
    static var ids: [String] { allCases.map(\.rawValue) }
}

/// Cloud recording through AsBroadcast. Off until the listener turns it on: before that nothing is sent anywhere.
///
/// Once on, the app signs in with Apple's App Transaction (an anonymous, Apple-signed record of this download; no
/// account, no name, no email), books recordings with the station's name and stream address, and sends App Store
/// purchases of minute packs to be checked and credited. See PRIVACY.md.
@Observable
final class RecordingService {
    private let settings: AppSettings
    let client: RecordingClient

    private(set) var balance: MinutesBalance?
    private(set) var recordings: [Recording] = []
    private(set) var repeats: [RecordingRepeat] = []
    private(set) var products: [Product] = []
    private(set) var isLoading = false
    /// The last problem, in words for the listener. Views show it and clear it.
    var problem: String?
    /// A purchase waiting for approval (Ask to Buy) or still being credited.
    private(set) var purchaseNote: String?

    private var updates: Task<Void, Never>?

    init(settings: AppSettings) {
        self.settings = settings
        client = RecordingClient(appTransaction: {
            let result = try await AppTransaction.shared
            return result.jwsRepresentation
        })
        if isEnabled { startListening() }
    }

    /// Built into this release and turned on by the listener.
    var isEnabled: Bool { FeatureFlags.recording && settings.recordingEnabled }

    /// AsBroadcast records plain Icecast / Shoutcast streams; HLS (segmented) streams can't be recorded.
    func canRecord(_ station: Station) -> Bool {
        guard FeatureFlags.recording, !station.isHLS else { return false }
        let scheme = station.streamURL.scheme?.lowercased()
        return scheme == "https" || scheme == "http"
    }

    func turnOn() {
        settings.recordingEnabled = true
        startListening()
        Task { await refresh() }
    }

    // MARK: Loading

    func refresh() async {
        guard isEnabled else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            if let fresh = try await client.signIn() { balance = fresh }
            async let b = client.balance()
            async let r = client.recordings()
            async let s = client.repeats()
            let (bal, recs, reps) = try await (b, r, s)
            balance = bal
            recordings = recs.items
            repeats = reps
        } catch let error as RecordingError {
            problem = Self.describe(error)
        } catch {
            problem = Self.describe(.offline)
        }
    }

    func loadProducts() async {
        guard products.isEmpty else { return }
        let found = (try? await Product.products(for: MinutePack.ids)) ?? []
        products = found.sorted { $0.price < $1.price }
    }

    // MARK: Recording

    func recordNow(_ station: Station, minutes: Int, title: String?) async -> Bool {
        await act { _ = try await $0.recordNow(station: Self.target(station), maxMinutes: minutes, title: title) }
    }

    func book(_ station: Station, start: Date, minutes: Int, title: String?) async -> Bool {
        await act {
            _ = try await $0.book(station: Self.target(station), start: start,
                                  end: start.addingTimeInterval(TimeInterval(minutes * 60)), title: title)
        }
    }

    /// Records a show from the station's weekly schedule every week.
    func recordEveryWeek(_ station: Station, title: String, weekday: Int, startMinute: Int, durationMinutes: Int,
                         timeZone: String) async -> Bool {
        guard let day = RecordingRepeat.dayName(weekday: weekday) else { return false }
        let start = String(format: "%02d:%02d", startMinute / 60 % 24, startMinute % 60)
        return await act {
            _ = try await $0.addRepeat(station: Self.target(station), days: [day], startTime: start,
                                       durationMinutes: min(max(durationMinutes, 1), 360), timeZone: timeZone, title: title)
        }
    }

    func stop(_ recording: Recording) async { _ = await act { _ = try await $0.stop(id: recording.id) } }
    func delete(_ recording: Recording) async { _ = await act { try await $0.delete(id: recording.id) } }
    func deleteRepeat(_ item: RecordingRepeat) async { _ = await act { try await $0.deleteRepeat(id: item.id) } }

    /// The recording with a fresh playback link (links last a few hours).
    func playable(_ recording: Recording) async -> Recording? {
        if recording.isPlayable() { return recording }
        do {
            let fresh = try await client.recording(id: recording.id)
            return fresh.isPlayable() ? fresh : nil
        } catch {
            problem = Self.describe(error)
            return nil
        }
    }

    /// Deletes everything AsBroadcast holds for this listener and turns recording off.
    func eraseAndTurnOff() async -> Bool {
        do {
            if settings.recordingEnabled { try await client.eraseEverything() }
        } catch {
            problem = Self.describe(error)
            return false
        }
        settings.recordingEnabled = false
        updates?.cancel()
        updates = nil
        balance = nil
        recordings = []
        repeats = []
        return true
    }

    private func act(_ work: (RecordingClient) async throws(RecordingError) -> Void) async -> Bool {
        do {
            try await work(client)
            await refresh()
            return true
        } catch {
            problem = Self.describe(error)
            if error == .outOfMinutes { await refresh() }
            return false
        }
    }

    // MARK: Buying minutes

    /// The token to buy with, so AsBroadcast credits the purchase to this listener only.
    func purchaseOptions() async -> Set<Product.PurchaseOption>? {
        do {
            try await client.signIn()
            guard let token = await client.accountToken else { return nil }
            return [.appAccountToken(token)]
        } catch {
            problem = Self.describe(error)
            return nil
        }
    }

    func handle(_ result: Product.PurchaseResult) async {
        switch result {
        case .success(let verification): await deliver(verification)
        case .pending: purchaseNote = String(localized: "Waiting for approval. Your minutes are added as soon as the purchase goes through.")
        case .userCancelled: break
        @unknown default: break
        }
    }

    /// Sends a purchase to AsBroadcast, then finishes it. Unfinished ones come back at the next launch and are sent again
    /// (AsBroadcast credits each order once).
    private func deliver(_ verification: VerificationResult<StoreKit.Transaction>) async {
        guard case .verified(let transaction) = verification, MinutePack.ids.contains(transaction.productID) else { return }
        do {
            let (_, newBalance) = try await client.submitPurchase(signedTransaction: verification.jwsRepresentation)
            balance = newBalance
            purchaseNote = nil
            await transaction.finish()
        } catch {
            purchaseNote = String(localized: "Your purchase went through. The minutes will be added the next time Glass Radio can reach AsBroadcast.")
        }
    }

    private func startListening() {
        guard updates == nil, FeatureFlags.recording else { return }
        updates = Task { [weak self] in
            for await verification in StoreKit.Transaction.unfinished { await self?.deliver(verification) }
            for await verification in StoreKit.Transaction.updates { await self?.deliver(verification) }
        }
    }

    // MARK: Helpers

    static func target(_ station: Station) -> RecordingStation {
        RecordingStation(id: station.id, name: station.name, streamURL: station.streamURL)
    }

    static func describe(_ error: RecordingError) -> String {
        switch error {
        case .outOfMinutes: String(localized: "You have no recording minutes left. Buy more to keep recording.")
        case .offline: String(localized: "Can't reach AsBroadcast. Check your connection and try again.")
        case .notAvailable: String(localized: "Recording isn't available on this copy of Glass Radio.")
        case .badReply: String(localized: "Something went wrong. Please try again.")
        case .server(_, _, let message): message.isEmpty ? String(localized: "Something went wrong. Please try again.") : message
        }
    }
}
