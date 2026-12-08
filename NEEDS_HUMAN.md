# Needs you

Things only you can do. Everything else is done or feature-flagged.

1. **App Store Connect API key (optional but recommended).** CONFIG had placeholders and no `.p8` exists on this Mac.
   Builds were signed and uploaded through the Xcode account signed in on this Mac instead.
   To let scripts check processing and manage TestFlight groups: App Store Connect › Users and Access › Integrations ›
   App Store Connect API › generate a key with the App Manager role, save it as
   `~/.appstoreconnect/private_keys/AuthKey_<KeyID>.p8`, then run `scripts/asc.py status` with
   `ASC_KEY_ID` and `ASC_ISSUER_ID` set.
