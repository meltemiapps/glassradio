import Foundation
import Observation
import DesignSystem

/// The listener's preferences, stored in UserDefaults on this device.
@Observable
final class AppSettings {
    private let defaults: UserDefaults

    var skin: Skin { didSet { defaults.set(skin.rawValue, forKey: "skin") } }
    /// Seconds of audio to buffer ahead; 0 = automatic.
    var bufferSeconds: Double { didSet { defaults.set(bufferSeconds, forKey: "bufferSeconds") } }
    var lowDataMode: Bool { didSet { defaults.set(lowDataMode, forKey: "lowDataMode") } }
    /// Tell Radio Browser when a station is played (helps its popularity lists). Off by default.
    var countClicks: Bool { didSet { defaults.set(countClicks, forKey: "countClicks") } }
    /// Sync favourites through the listener's private iCloud database. Off by default; applies at next launch.
    var cloudSync: Bool { didSet { defaults.set(cloudSync, forKey: "cloudSync") } }
    /// Show a Latin reading under names in other scripts.
    var showLatinNames: Bool { didSet { defaults.set(showLatinNames, forKey: "showLatinNames") } }
    /// Region for the first screen's popular stations. Empty = from the device's region setting.
    var homeRegion: String { didSet { defaults.set(homeRegion, forKey: "homeRegion") } }
    /// Default reminder lead time in minutes.
    var reminderLead: Int { didSet { defaults.set(reminderLead, forKey: "reminderLead") } }
    /// Cloud recording through AsBroadcast. Off until the listener turns it on (nothing is sent before that).
    var recordingEnabled: Bool { didSet { defaults.set(recordingEnabled, forKey: "recordingEnabled") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        skin = Skin(stored: defaults.string(forKey: "skin") ?? Skin.aegean.rawValue)
        bufferSeconds = defaults.object(forKey: "bufferSeconds") as? Double ?? 0
        lowDataMode = defaults.bool(forKey: "lowDataMode")
        countClicks = defaults.bool(forKey: "countClicks")
        cloudSync = defaults.bool(forKey: "cloudSync")
        showLatinNames = defaults.object(forKey: "showLatinNames") as? Bool ?? true
        homeRegion = defaults.string(forKey: "homeRegion") ?? ""
        reminderLead = defaults.object(forKey: "reminderLead") as? Int ?? 10
        recordingEnabled = defaults.bool(forKey: "recordingEnabled")
    }

    /// The region whose popular stations open the app: the setting, else the device's region, else none (worldwide).
    var effectiveRegion: String? {
        if !homeRegion.isEmpty { return homeRegion }
        return Locale.current.region?.identifier
    }
}

/// Features that are built but switched off in this release, with the reason in DECISIONS.md.
enum FeatureFlags {
    /// On-device live transcription of the stream (SpeechAnalyzer). Off: see DECISIONS.md.
    static let liveTranscription = false
    /// Cloud recording through AsBroadcast, paid for with minute packs. Still opt-in per listener: see DECISIONS.md.
    static let recording = true
    /// CarPlay audio. Needs an entitlement Apple grants on request: see NEEDS_HUMAN.md.
    #if CARPLAY
    static let carPlay = true
    #else
    static let carPlay = false
    #endif
}
