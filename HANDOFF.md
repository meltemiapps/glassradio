# Handoff: Glass Radio 1.0.0

**Latest build:** 1.0.0 (202612080346), iOS and macOS, in TestFlight internal group "Meltemi Internal".
Earlier builds 202612080229 and 202612080304 are also in the group; install the newest.

## Install
Open TestFlight on your iPhone, iPad and Mac and install Glass Radio.

## Try first
1. Discover: tap play on a station, then lock the phone and use the lock-screen controls and Live Activity.
2. Search "jazz" or a town, save a few stations with the heart, then make a category in Favourites.
3. Open a station, add a weekly show with a reminder, and set a wake alarm in Settings › Wake to a Station.

## Flagged off
- **CarPlay:** needs Apple's CarPlay audio entitlement (NEEDS_HUMAN.md, DECISIONS 14).
- **Live transcription:** not reliable enough on a live stream yet (DECISIONS 7).

## Needs you
See NEEDS_HUMAN.md: CarPlay entitlement request, optional App Store Connect API key, approving Mac UI automation
once, the App Review screen recording, website pages for privacy/support/marketing, optional Retina recapture of
Mac screenshots, and slimming the QA screenshots before you publish the source.

## Where things are
- Code: `App/`, `Widgets/`, `Shared/`, `Packages/` (RadioBrowserKit, StreamKit, FeedKit, Persistence, DesignSystem).
- Docs: README.md, docs/ARCHITECTURE.md, DECISIONS.md, LESSONS.md, PRIVACY.md, CHANGELOG.md.
- QA: qa/TEST_REPORT.md, qa/DESIGN_REVIEW.md, qa/screenshots/.
- Store: release/ (APP_REVIEW_NOTES.md, APP_STORE_METADATA.md, SCREEN_RECORDING_SCRIPT.md, SCREENSHOTS/).
- Nothing was pushed to any remote, nothing submitted for review, no pricing or availability changed.

## Note on testing
radio-browser.info returned 503 ("no available server") during the final checks. The app showed its offline banner
with cached stations, as designed. If Discover is empty when you first open it, the directory may still be down.
