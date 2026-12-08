# Progress

Re-read this first after a restart.

## Current phase
Done: 1.0.0 (202612080346) uploaded for iOS and macOS, TestFlight internal group "Meltemi Internal".

## Done (green)
- Packages: RadioBrowserKit 18, StreamKit 17, FeedKit 53, Persistence 8 tests; TSan and ASan clean.
- App: iPhone tabs, iPad/Mac split view, Discover, Search (country, town, language, genre), Near Me (offline
  gazetteer), Favourites with categories and smart groups, Recents, OPML/M3U/PLS import and export, station pages
  with editable contacts, people and weekly shows, reminders, Add to Calendar, wake alarms (AlarmKit), sleep timer,
  AirPlay, lock-screen controls, App Intents and Shortcuts, widgets, Live Activity, Mac menu bar player.
- Localised in English (U.K.), Greek and Spanish (Mexico); catalogue tests.
- Unit and UI tests green on iPhone and iPad; Mac unit tests green (Mac UI tests need automation approval).
- #Preview for every view (`App/Sources/Views/Previews.swift` plus per-file previews).
- Design review (`qa/DESIGN_REVIEW.md`), test report (`qa/TEST_REPORT.md`), screenshots for all three devices.
- `release/`: review notes, recording script, metadata, store screenshots (63).
- Builds: 202612080229, 202612080304, 202612080346 uploaded; release archives have zero warnings.

## Flagged off
- CarPlay (entitlement), live transcription (DECISIONS 7, 14).

## Commands
- Build: `scripts/build.sh ios mac`
- Tests: `scripts/test.sh all ios|ipad|mac`
- Screenshots: `scripts/screenshots.sh ios|ipad`, `scripts/mac_screenshots.sh`, `scripts/store_screenshots.sh`
- Release: `scripts/release.sh` (archives and uploads both platforms; never submits for review)
