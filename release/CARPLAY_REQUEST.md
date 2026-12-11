# CarPlay audio entitlement request

Where: https://developer.apple.com/contact/carplay/ (sign in with the Meltemi Apps developer account).

- **App name:** Glass Radio
- **Bundle ID:** com.meltemiapps.glassradio
- **App Store link:** https://apps.apple.com/app/glass-radio/id6844295223
- **CarPlay app category:** Audio
- **Description of the CarPlay experience (paste):**

  Glass Radio is a free, open-source internet radio app (GPL-3.0) with no tracking and no data collection. In CarPlay
  it shows two tabs, Favourites and Recently Played, built with CPListTemplate inside a CPTabBarTemplate. Choosing a
  station starts the live stream and opens the shared Now Playing template (CPNowPlayingTemplate) with play/pause and
  previous/next favourite. There is no text entry, video or browsing beyond these lists while driving; stations are
  saved on the iPhone. Playback uses AVPlayer with MPNowPlayingInfoCenter and MPRemoteCommandCenter.

After Apple grants it, add `com.apple.developer.carplay-audio` = true to `App/Support/GlassRadio-iOS.entitlements` and
upload a new build.
