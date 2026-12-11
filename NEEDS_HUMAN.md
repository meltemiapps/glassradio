# Needs you

Things only you can do. Everything else is done or feature-flagged.

1. **App Store Connect API key (optional but recommended).** CONFIG had placeholders and no `.p8` exists on this Mac.
   Builds were signed and uploaded through the Xcode account signed in on this Mac instead.
   To let scripts check processing and manage TestFlight groups: App Store Connect › Users and Access › Integrations ›
   App Store Connect API › generate a key with the App Manager role, save it as
   `~/.appstoreconnect/private_keys/AuthKey_<KeyID>.p8`, then run `scripts/asc.py status` with
   `ASC_KEY_ID` and `ASC_ISSUER_ID` set.

2. **CarPlay audio entitlement.** Requested 11 Dec 2026; waiting for Apple. Request it at developer.apple.com/contact/carplay (Audio app); a ready-to-paste
   request is in `release/CARPLAY_REQUEST.md`. When granted, add `com.apple.developer.carplay-audio` to
   `App/Support/GlassRadio-iOS.entitlements` and regenerate the provisioning profile (Xcode does this automatically).
   The CarPlay screens (favourites, recently played, now playing) are built since 1.1.

3. **Mac UI tests: approve UI automation once.** Run `scripts/test.sh ui mac` while at the Mac and approve the
   "Enable UI Automation" prompt (password or Touch ID). Unattended runs time out at that step.

4. **Done (9 December 2026).** ~~**App Review screen recording.** Follow `release/SCREEN_RECORDING_SCRIPT.md` on a real iPhone (Control Centre ›
   Screen Recording), then upload it with the review notes when you submit. Not needed for TestFlight.~~ A 100-second cut of two iPhone recordings was attached to
   the iOS and Mac 1.0 submissions.

5. **Done (9 December 2026).** ~~**Website pages.** App Store metadata points to `https://meltemiapps.co.uk/glassradio/` (marketing),
   `/glassradio/support/` and `/glassradio/privacy/`. Add those pages to meltemiapps-site (copy from `PRIVACY.md` and
   `README.md`) before submission.~~ Pages are live and show the App Store badge.

6. **App Store screenshots of the Mac (optional).** The Mac set was captured on a 1080p display and scaled 2× to
   2880 × 1800. It is accepted by App Store Connect but slightly soft; recapture on a Retina display with
   `scripts/mac_screenshots.sh` if you prefer.

7. **Publishing the source.** Nothing has been pushed. The repository includes ~190 MB of QA screenshots under
   `qa/screenshots/`; consider removing them from history (or using Git LFS) before publishing.
