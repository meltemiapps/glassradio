# Decisions

Newest last. Each entry: what, why.

1. **No RadioDemo found.** `DEMO_PATH` (`/Volumes/P310-01/Developer/GlassRadio/RadioDemo`) did not exist and Spotlight finds no
   "RadioDemo" or "OpenRadio" project anywhere on this Mac. Akroasi (same family, shipped) is used as the approved visual
   reference instead: its Theme, backdrop, card rows, glass controls and pill picker.
2. **Colour: Akroasi wins.** Akroasi's shipped palette differs from the brief's sapphire tokens. Per section 1, Akroasi's values
   are used: backdrop `#1A2D3C → #0F1A24` with a `#2E5A6A` glow, accent `#5CC8C8` (ink `#0F1C26` on it), secondary text
   `#A6B7C3`, solid surface `#16263A`. All colours live in `DesignSystem.Theme`, so a switch to the sapphire tokens is a one-file
   change. The brief's sapphire values are kept as `Theme.sapphire*` constants, unused, for that purpose.
3. **Signing without the App Store Connect API key.** CONFIG had placeholders for Team ID, Key ID, Issuer ID and key path, and no
   `.p8` exists on this Mac. Team ID `YOUR_TEAM_ID` comes from Akroasi's git-ignored `Config/Local.xcconfig` (the user's own team).
   Archive and upload use the Xcode account that is signed in on this Mac (`-allowProvisioningUpdates`, no `-authenticationKey*`),
   the same way Akroasi shipped. Steps that need the API (processing status, internal group) are in NEEDS_HUMAN.md.
4. **Project generation:** XcodeGen (`project.yml`), as in Akroasi. The `.xcodeproj` is generated and git-ignored.
5. **Simulators:** none existed on this Mac. Created one iPhone 17 Pro and one iPad Pro 13-inch (M5) on iOS 27.2 (the newest
   runtime), because the brief asks for them. They are reused for every run and shut down afterwards.
6. **Near Me without sending coordinates anywhere.** MapKit's reverse geocoder sends coordinates to Apple, and Radio Browser's
   geo search would send them to the directory. Instead the app bundles a GeoNames city list (cities over 20,000 people,
   27,602 places, 1 MB, CC BY 4.0, credited in About) and finds the nearest town on device. Location is requested only when
   the listener taps Near Me, at reduced accuracy (`NSLocationDefaultAccuracyReduced`), once, and not stored. The directory
   receives the town, region and country names only.
7. **Live transcription is off.** SpeechAnalyzer on a live stream would need the audio tap path to run continuously, which
   costs battery and is hard to test with real stations. The code path is behind `FeatureFlags.liveTranscription = false`;
   publisher transcripts (Podcasting 2.0 `podcast:transcript`) are fully supported for recorded shows.
8. **Layout: tabs on iPhone, two-column split on iPad and Mac.** Discover, Favourites, Schedule and Search are tabs on iPhone
   (search as the system search tab, the mini player as the tab bar accessory). iPad and Mac use a sidebar with the same
   sections plus Browse shortcuts and categories, and a glass playback bar along the bottom. A three-column split was tried in
   design and rejected: a station list rarely needs a third column, and the station page reads better wide.
9. **Now Playing opens with a zoom transition** from the mini player (`matchedTransitionSource` + `.navigationTransition(.zoom)`)
   on iPhone; on iPad and Mac it is a sheet from the playback bar.
10. **Wake alarms.** iPhone and iPad use AlarmKit (rings in Silent mode and Focus, with Stop and Play buttons; Play runs an App
    Intent that opens the app and plays the station). If AlarmKit permission is refused, and on the Mac, a time-sensitive
    notification with a Play button is used instead. The iOS 26.0 form of the alert API is used so 26.0 devices work.
11. **Mini player on iOS 26.0.** `tabViewBottomAccessory(isEnabled:)` needs 26.1; on 26.0 the accessory is always present.
12. **Strings.** One String Catalog per target (`Localizable`, `AppShortcuts`, `InfoPlist`), generated from the compiler's
    extracted strings by `scripts/sync_strings.py` so the catalog can't miss a key; a unit test fails the build if any key lacks
    an `el` or `es-MX` translation.
13. **Debug-only sample directory.** `-GRSampleData` swaps the network for 18 fictional stations and a bundled tone, so UI
    tests, screenshots and App Review demos never depend on third-party streams. It is compiled out of Release builds
    (`#if DEBUG`), and the tone is excluded from Release by `EXCLUDED_SOURCE_FILE_NAMES`.
14. **CarPlay is off until Apple grants the entitlement.** CarPlay audio apps need `com.apple.developer.carplay-audio`, which Apple grants on request. Without it a CarPlay scene
    cannot launch in the simulator or on a device, so it could not be tested here. `FeatureFlags.carPlay` stays off, the
    `CARPLAY` compile flag is reserved, and the request is in NEEDS_HUMAN.md. Lock-screen, AirPlay and Siri controls
    already cover in-car use through the phone's Now Playing.
15. **Station logos load only over HTTPS.** App Transport Security allows plain HTTP for stream audio (`NSAllowsArbitraryLoadsInMedia`) but not images. Logo
    URLs are upgraded from http to https; when a site has no HTTPS the monogram shows instead. No ATS exceptions added.
