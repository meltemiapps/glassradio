# Lessons for Glass Radio

Sources: Akroasi (`/Volumes/P310-01/Developer/PodcastApp`, 24 commits, shipped 1.0.0 to TestFlight on iOS and macOS),
its `docs/TESTFLIGHT.md`, `docs/appstore/review-notes.md`, and the Meltemi Apps submission checklist in the brief.

## From Akroasi's history (each one cost a rebuild, an upload or a design pass)

| # | What went wrong in Akroasi | Commit | How Glass Radio avoids it |
|---|---|---|---|
| 1 | The `pcast` URL scheme is reserved by Apple; App Store Connect rejected the upload. | 5f133c9 | Only `glassradio://`. No other schemes. |
| 2 | `NSAllowsArbitraryLoads = YES` (blanket ATS off). Works, but invites a review question. | project.yml | `NSAllowsArbitraryLoadsInMedia = YES` only, explained in the review notes. Directory, feeds and artwork use HTTPS. |
| 3 | A "Standard" look drew the plain system background; on a light-mode device the glass had nothing to refract and the app looked unstyled. | 9937854 | Every screen draws the skin backdrop (`SkinBackground`). The dark look is the default. |
| 4 | macOS `.glass` / `.glassProminent` buttons fill with the tint and force a white label: about 2:1 on the teal, white on white in Light. | 3841a82, b8c60fb | `AccentButtonStyle` (own filled capsule with `onAccent` ink) and `MacGlassButtonStyle` on macOS. |
| 5 | Long Greek and French words were squeezed in equal-width segmented pills. | 442ba67 | `ProportionalHStack` for pills; screenshots in every language; `minimumScaleFactor` only as a last resort. |
| 6 | Accessibility text sizes broke row and Now Playing layouts. | efdd5d6, 5e3d7af | `ViewThatFits` / stacked layouts at AX sizes; Now Playing scrolls; capped control bars. |
| 7 | UI tests were flaky on iPad: the sidebar and mini player stay in the tree under a sheet, so `firstMatch` hit a hidden control. | fef5ee8, 6cd6ce7 | Test helper `visibleButton` picks the hittable match; stable accessibility identifiers on every control. |
| 8 | CI: relative entitlement paths resolved from the package, not the project. | dc2cdd0 | CI passes absolute paths; CI signs ad hoc with local-only entitlements. |
| 9 | iCloud container could fail during automatic signing. | docs/TESTFLIGHT.md | A local-only entitlements file is ready; the app falls back to on-device SwiftData. iCloud is off by default. |
| 10 | Catalog keys went missing or stale between languages. | 442ba67 | A unit test fails on any missing or untranslated key in each String Catalog. |
| 11 | Placeholder support address shipped in the legal texts until the last pass. | 00021cb | Real addresses (`support@meltemiapps.co.uk`, meltemiapps.co.uk URLs) from the first commit. |
| 12 | Sample/test data used real show names in screenshots. | 00021cb | Fictional stations only, from a debug-only sample directory (`-GRSampleData`), never in Release. |

## From the submission checklist (always applied)

- **Guideline 2.1 holds:** `release/APP_REVIEW_NOTES.md` written with the exact five headings, and a screen recording script.
- **Duplicate build number:** `CFBundleVersion` is a UTC timestamp `YYYYMMDDHHmm`, set by `scripts/release.sh` at archive time; `MARKETING_VERSION = 1.0.0`.
- **Missing Compliance:** `ITSAppUsesNonExemptEncryption = NO` in the app and the widget extension.
- **Icons:** 1024 px App Store icon with no alpha (checked by `scripts/check_icons.sh`), full macOS sizes, plus an Icon Composer-style `.icon` is not produced by command-line tools, so the asset catalog icon is used (see DECISIONS).
- **Mac sandbox:** App Sandbox with `com.apple.security.network.client`, Hardened Runtime on.
- **Plain-HTTP streams:** `NSAllowsArbitraryLoadsInMedia` only.
- **Background audio:** `UIBackgroundModes = audio`; `AVAudioSession` `.playback` activated before play.
- **Purpose strings:** location when-in-use (en-GB, el, es-MX), calendar write-only, alarms. No microphone or speech strings unless those features ship.
- **Privacy manifest** in the app and the widget extension; matches "Data Not Collected".
- **Entitlements needing approval:** CarPlay audio is compiled behind `CARPLAY` and off; request steps in NEEDS_HUMAN.md.
- **Extensions and App Groups:** widgets `com.meltemiapps.glassradio.widgets`, group `group.com.meltemiapps.glassradio`; automatic signing registers them.
- **iPad multitasking:** all four orientations on iPad; no `UIRequiresFullScreen`.
- **macOS upload:** its own archive and `.pkg` upload to the same record, same bundle ID.
- **Internal TestFlight group** only (no Beta App Review).
- **Fictional stations only** in sample data and screenshots.
- **Deep links:** `glassradio://`.

## Learned on Glass Radio
- **macOS App Groups need the Team ID prefix** (`<TEAMID>.com.example.app`), not `group.*`. With `group.*` a development
  build blocks on the first write to the container while macOS asks for "access data from other apps", and XCUITest sees
  an app with no window. Also: never write to the container on the main thread at launch.
- **iOS 26 search tab:** put `.searchable` on the `TabView` and add `.tabViewSearchActivation(.searchTabSelection)`;
  `.searchable` inside the search tab's stack shows no field at all.
- **`onChange(of:)` skips the initial value.** Requests set before a view appears (cold-start deep links, Handoff)
  need `initial: true`.
- **XCUITest first launch can drop its launch arguments.** Do a warm-up launch, and verify sample data before a
  screenshot.
