# Needs you

Things only you can do. Everything else is done or feature-flagged.

0. **Recording (AsBroadcast), before it ships.** The code is on branch `asbroadcast-recording`; `FeatureFlags.recording`
   turns the whole feature off if needed.
   - **Build and test on the Mac.** It was written on Linux without Xcode, so it has never been compiled. Run
     `xcodegen generate`, then `scripts/test.sh`, fix anything the compiler finds, and run `scripts/sync_strings.py` to check the
     String Catalog.
   - **App Store Connect › In-App Purchases:** create three **consumables** with exactly these product IDs:
     `com.meltemiapps.glassradio.rec.3h` (3 hours, suggested £0.99), `com.meltemiapps.glassradio.rec.10h` (10 hours, £2.49)
     and `com.meltemiapps.glassradio.rec.30h` (30 hours, £5.99), each with a display name and description in en-GB, el and
     es-MX. AsBroadcast already credits 180 / 600 / 1800 minutes for them.
   - **App Store Connect › App Information › App Store Server Notifications (Version 2):** set the Production and Sandbox
     URLs to `https://dashboard.asbroadcast.co.uk/v1/app/stores/apple/01M9EDHSR8TEY656G354FY0MTT` (refunds take minutes back).
   - **Test with TestFlight**, not an Xcode build: AsBroadcast only accepts App Transactions signed by Apple (TestFlight or
     the App Store), and sandbox purchases are accepted while AsBroadcast has test purchases switched on for Glass Radio.
   - **App privacy label:** change from "Data Not Collected" to User ID, Purchase History and Other Usage Data (linked to
     the user, not used for tracking, App Functionality). See PRIVACY.md. Update the privacy page on meltemiapps.co.uk.
   - **Rights:** decide and record the basis for recording broadcasts for users (licences / broadcaster permission, which
     countries), and fill in the placeholder in `release/APP_REVIEW_NOTES.md` section 5.

1. **App Store Connect API key (optional but recommended).** CONFIG had placeholders and no `.p8` exists on this Mac.
   Builds were signed and uploaded through the Xcode account signed in on this Mac instead.
   To let scripts check processing and manage TestFlight groups: App Store Connect › Users and Access › Integrations ›
   App Store Connect API › generate a key with the App Manager role, save it as
   `~/.appstoreconnect/private_keys/AuthKey_<KeyID>.p8`, then run `scripts/asc.py status` with
   `ASC_KEY_ID` and `ASC_ISSUER_ID` set.

2. **CarPlay audio entitlement.** Request it at developer.apple.com/contact/carplay (Audio app). When granted, add
   `com.apple.developer.carplay-audio` to `App/Support/GlassRadio-iOS.entitlements` and set
   `GLASSRADIO_FLAGS = CARPLAY` in `Config/Base.xcconfig`. The CarPlay templates (favourites, recents, now playing)
   are not built yet: without the entitlement they cannot be run or tested. `FeatureFlags.carPlay` is off.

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
