# Contributing

Thank you for helping. Small, focused pull requests are easiest to review.

1. Generate the project with `xcodegen generate` (see README). Don't commit `GlassRadio.xcodeproj`.
2. Keep the build at **zero warnings** with Swift 6 strict concurrency.
3. Add or update tests: Swift Testing in the package or `AppTests`, XCUITest in `UITests` for user-visible flows.
   Run `scripts/test.sh` before opening a pull request.
4. Every view needs a `#Preview`. Every new user-facing string needs Greek and Mexican Spanish translations: run
   `scripts/sync_strings.py` after building, then fill in the new entries in the `.xcstrings` files. The
   `LocalizationTests` suite fails if one is missing.
5. Respect privacy: no analytics, no third-party SDKs, no new network destinations without discussion. Never send the
   listener's location or identifiers anywhere.
6. Accessibility: label icon-only buttons, support Dynamic Type up to the largest accessibility size, honour Reduce Motion
   and Reduce Transparency, and keep 4.5:1 contrast.

## Licence of contributions

By submitting a contribution you confirm that you wrote it (or have the right to submit it) and you agree that:

1. it is licensed to everyone under the GNU General Public License, version 3 or later, like the rest of Glass Radio; and
2. you also grant Meltemi Apps a perpetual, worldwide, non-exclusive, royalty-free licence to use, modify and distribute
   it, including in the official Glass Radio apps on Apple's App Store and under other terms Meltemi Apps chooses.

Add a `Signed-off-by: Your Name <email>` line to each commit (`git commit -s`) to confirm this
([Developer Certificate of Origin](https://developercertificate.org)).
