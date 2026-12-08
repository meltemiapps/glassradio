# Test report

Date: 8 December 2026. Xcode 27.2, iOS 27.2 simulators, macOS 26 (this Mac mini).
Result bundles: `build/results/` (git-ignored). Scripts: `scripts/test.sh [unit|ui|all] [ios|ipad|mac]`.

## Summary

| Suite | iPhone 17 Pro | iPad Pro 13-inch (M5) | Mac |
| --- | --- | --- | --- |
| App unit tests (Swift Testing, 13) | ✅ 13/13 | ✅ 13/13 ¹ | ✅ 13/13 |
| RadioBrowserKit (18) | ✅ | ✅ | ✅ `swift test` |
| StreamKit (17, incl. local stream server) | ✅ | ✅ | ✅ `swift test` |
| FeedKit (53) | ✅ | ✅ | ✅ `swift test` |
| Persistence (8) | ✅ | ✅ | ✅ `swift test` |
| UI smoke tests (XCUITest, 6) | ✅ 6/6 | ✅ 6/6 | ⚠️ see below |
| Runtime warnings (Main Thread Checker, UI hangs) | 0 | 0 | 0 in app tests |
| Localisation catalogue tests (el, en-GB, es-MX) | ✅ | ✅ | ✅ |

Totals: iPhone 115 passed, 0 failed; iPad 115 passed, 0 failed.

¹ The first iPad run's app-unit bundle failed with "The test runner hung before establishing connection" and the
next with "Simulator device failed to launch" (cold simulator after install). The third run passed. Everything else
in that run passed first time. Same flake was seen once on iPhone earlier.

## Sanitizers

| Target | Thread Sanitizer | Address Sanitizer |
| --- | --- | --- |
| RadioBrowserKit, StreamKit, FeedKit, Persistence (`swift test --sanitize`) | ✅ 0 reports | ✅ 0 reports |
| App unit tests, iPhone simulator | ✅ | ✅ |
| UI smoke tests, iPhone simulator | ✅ 6/6, 0 reports | — |

## Builds

- Debug, iOS Simulator and macOS: 0 errors, 0 warnings (`scripts/build.sh ios mac`).
- Release archives, iOS and macOS: 0 warnings (`scripts/release.sh`).
- Swift 6 language mode, strict concurrency complete, warnings-as-errors in CI.

## Mac UI tests

The Mac smoke suite passed once early on (1/1 at the time). Later runs failed first because of the App Group stall
(fixed), then with "Timed out while enabling automation mode" / "test runner hung before establishing connection".
macOS needs a person at the Mac to approve UI automation for the test runner (an authentication prompt), which an
unattended session cannot do. Listed in NEEDS_HUMAN.md. The same flows are covered on iPhone and iPad, and the Mac
build was exercised by `scripts/mac_screenshots.sh` (all 7 scenes × 3 languages × 2 looks launched and rendered).

## Manual checks

- Real launch (no debug arguments) on iPhone: Discover loads; with radio-browser.info returning 503 at the time of
  testing (`all.api.radio-browser.info` "no available server"), the app showed the offline banner and the cached
  stations, as designed.
- Dynamic Type Accessibility XL: station page header now stacks; action buttons wrap. Discover rows wrap names.
- Station logos served over plain HTTP were blocked by App Transport Security; they are now upgraded to HTTPS,
  falling back to the monogram.
