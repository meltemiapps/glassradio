import Foundation
import Testing
import RadioBrowserKit
import RecordingKit
@testable import GlassRadio

@Suite("Recording")
@MainActor
struct RecordingTests {
    private func station(_ url: String, hls: Bool = false) -> Station {
        Station(id: "st-1", name: "Kyma FM", streamURL: URL(string: url)!, isHLS: hls)
    }

    @Test func productIDsMatchWhatAsBroadcastCredits() {
        // AsBroadcast credits 180 / 600 / 1800 minutes for exactly these IDs; App Store Connect must use the same.
        #expect(MinutePack.ids == ["com.meltemiapps.glassradio.rec.3h", "com.meltemiapps.glassradio.rec.10h",
                                   "com.meltemiapps.glassradio.rec.30h"])
        #expect(MinutePack.allCases.map(\.hours) == [3, 10, 30])
    }

    @Test func onlyPlainStreamsCanBeRecorded() {
        let service = RecordingService(settings: AppSettings(defaults: UserDefaults(suiteName: "recording-tests")!))
        #expect(service.canRecord(station("https://example.com/live.mp3")))
        #expect(service.canRecord(station("http://example.com:8000/stream")))
        #expect(!service.canRecord(station("https://example.com/live.m3u8", hls: true)), "HLS can't be recorded")
        #expect(!service.canRecord(station("rtsp://example.com/live")))
    }

    @Test func recordingIsOffUntilTheListenerTurnsItOn() {
        let defaults = UserDefaults(suiteName: "recording-tests-optin")!
        defaults.removePersistentDomain(forName: "recording-tests-optin")
        let settings = AppSettings(defaults: defaults)
        let service = RecordingService(settings: settings)
        #expect(!service.isEnabled)
        settings.recordingEnabled = true
        #expect(service.isEnabled == FeatureFlags.recording)
        #expect(AppSettings(defaults: defaults).recordingEnabled, "the choice is remembered")
    }

    @Test func messagesForEveryError() {
        for error: RecordingError in [.outOfMinutes, .offline, .notAvailable("x"), .badReply, .server(status: 400, code: "x", message: "")] {
            #expect(!RecordingService.describe(error).isEmpty)
        }
        #expect(RecordingService.describe(.server(status: 400, code: "invalid_time", message: "end must be after start")) == "end must be after start")
    }
}
