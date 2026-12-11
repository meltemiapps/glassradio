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
   `.p8` exists on this Mac. The Team ID comes from the git-ignored `Config/Local.xcconfig` (see `Config/Local.xcconfig.example`).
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
7. **Live captions read their own copy of the stream (1.1).** Borrowing the player's audio failed: an audio-mix tap gets
   nothing from HLS, and on iPhone usually nothing from Icecast streams either; `AVPlayerItemSampleBufferOutput` is HLS-only
   and OS 27+. So `CaptionFeed` opens the resolved stream a second time while captions are on and decodes it itself:
   `AudioFileStream` + `AVAudioConverter` for MP3/AAC, and for HLS the playlist (lowest-bandwidth or audio-only variant)
   with the audio demultiplexed from MPEG-TS or packed-audio segments. Plain-HTTP stations go over Network.framework,
   because App Transport Security allows plain HTTP to AVFoundation only. Cost: a second, usually small, download while
   captions are on, and captions not exactly in step with the audio. Encrypted or fMP4 HLS is not supported.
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
14. **CarPlay is built and waits for Apple's entitlement (1.1).** `CarPlaySceneDelegate` shows Favourites and Recently
    Played as list tabs and pushes the system Now Playing template. The scene is declared in Info.plist; only the
    simulator build is signed with `com.apple.developer.carplay-audio` (App/Support/GlassRadio-iOS-Simulator.entitlements).
    Device builds leave it out until Apple grants it (NEEDS_HUMAN.md); then add the key to GlassRadio-iOS.entitlements.
    Checked 11 Dec 2026: Apple has not granted `com.apple.developer.carplay-audio` to the app ID, so a signed build with
    it fails ("not found and could not be included in profile"). Device Hub (Xcode 27) has no CarPlay for simulators
    and the iOS 27.2 simulator's car screen stays black, so the lists are covered by `AppTests/CarPlayTests.swift`.
14b. **Apple Watch is a remote, not a player (1.1).** Streaming on the watch would need its own audio session, network
    and battery budget for little gain; the watch controls the iPhone over WatchConnectivity instead.
15. **Station logos load only over HTTPS.** App Transport Security allows plain HTTP for stream audio (`NSAllowsArbitraryLoadsInMedia`) but not images. Logo
    URLs are upgraded from http to https; when a site has no HTTPS the monogram shows instead. No ATS exceptions added.
16. **Apple TV is its own target with its own screens, sharing everything else.** `GlassRadioTV` compiles the app's model
    (`App/Sources/Model`), artwork, feed and show-playback services and the five packages, plus TV-only views in `TV/Sources`.
    The iPhone/iPad/Mac views were not reused: they are built for touch and pointer, and TV needs focus, 10-foot type and
    shelves. Same bundle ID as the app, so it joins the existing App Store record as a universal purchase. Left out on TV:
    Near Me (no useful location on Apple TV), reminders, alarms and calendar (tvOS notifications can't show alerts; no
    EventKit or AlarmKit), widgets, Live Activity, Handoff, sharing, and editing profiles, schedules or categories (typing
    on TV is slow; do it on another device and sync). Contacts and social links show as text because Apple TV has no browser.
17. **iCloud sync is on by default on Apple TV** (when the TV is signed in to iCloud), unlike iPhone, iPad and Mac where it
    is off by default. Apple TV may purge an app's local storage, and the main way to get favourites onto a TV is from
    another device. The data goes only to the listener's own private iCloud database; nothing reaches Meltemi Apps. The
    listener can turn it off in Settings.
18. **TV focus look.** Tiles and buttons are clear Liquid Glass that lift 8%, cast a shadow and take the accent tint when
    focused (`TVGlassStyle`); the main action fills with the accent colour. Select plays a station in place; press and hold
    for Save and the station page; the Siri Remote's Play/Pause button works on every screen. Now Playing is a full-screen cover, not a tab: a sixth
    tab doesn't fit the tvOS tab bar and cut off Search. UI tests in `TVUITests` drive it with the Siri Remote.
