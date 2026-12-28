# Glass Radio

<a href="https://apps.apple.com/app/id6844295223"><img src="https://tools.applemarketingtools.com/api/badges/download-on-the-app-store/black/en-us" alt="Download on the App Store" height="40"></a>

<a href="https://play.google.com/store/apps/details?id=com.meltemiapps.glassradio"><img src="https://play.google.com/intl/en_us/badges/static/images/badges/en_badge_web_generic.png" alt="Get it on Google Play" height="60"></a>

Internet radio for iPhone, iPad, Mac and Apple TV. Find any of the 50,000 stations in the community
[Radio Browser](https://www.radio-browser.info) directory, save the ones you love, see what's on, and wake up to them.

- **Find**: search everything at once (stations, countries, regions, languages, genres); browse by country, region,
  language or genre with alphabet indexes that follow your language (Greek Α–Ω, Spanish Ñ); Near Me works out your town on
  the device.
- **Keep**: favourites in one tap, your own categories, smart groups by country and language, recently played, import and
  export as M3U, PLS, OPML or JSON.
- **Listen**: lock-screen and Control Centre controls, AirPlay, live song titles, sleep timer with fade, reconnects on bad
  signal, low data mode, widgets, a Live Activity and Dynamic Island, Siri ("Play Kyma in Glass Radio"), and a Mac menu bar
  player.
- **Know the station**: your own notes, contacts and social links per station, people, the weekly schedule in station time
  and your time, reminders with a Play button, calendar entries, and Podcasting 2.0 shows with chapters, transcripts and
  credits.
- **Private**: no accounts, analytics, ads or tracking. iCloud sync is optional and off by default. See [PRIVACY.md](PRIVACY.md).

Available in English (U.K.), Greek and Spanish (Mexico).

## Status

- **iPhone and iPad:** 1.1.2, on the [App Store](https://apps.apple.com/app/glass-radio/id6844295223).
- **Apple TV:** 1.1.2, on the App Store (target `GlassRadioTV`, scheme "Glass Radio TV", sources in `TV/`).
- **Mac:** on the App Store. 1.1.2 is waiting for App Review.
- **Apple Watch:** comes with the iPhone app.
- **Web:** listen in your browser at [glassradio.online](https://glassradio.online).
- **Android:** on [Google Play](https://play.google.com/store/apps/details?id=com.meltemiapps.glassradio).

## Build

Requirements: Xcode 26 or later, [XcodeGen](https://github.com/yonaskolb/XcodeGen). Deployment targets: iOS, iPadOS,
macOS and tvOS 26.

```sh
cp Config/Local.xcconfig.example Config/Local.xcconfig   # put your Team ID in it (git-ignored)
xcodegen generate
open GlassRadio.xcodeproj
```

`scripts/build.sh` builds iOS and macOS from the command line (`scripts/build.sh tv` for Apple TV); `scripts/test.sh` runs every test suite. Everything the build
writes goes in `build/`.

### Running without the network

Launch with `-GRSampleData` (Debug only) to use a built-in directory of fictional stations and a local test tone. Add
`-GRSampleLibrary` for a ready-made library with categories, a schedule and people.

## Layout

| Path | What |
| --- | --- |
| `App/` | The app: SwiftUI views, the app model, services (reminders, alarms, Near Me, widgets bridge, App Intents) |
| `Widgets/` | Widget extension: favourites widgets and the Live Activity |
| `Shared/` | Code compiled into both: deep links, widget snapshot, Live Activity attributes |
| `Packages/RadioBrowserKit` | Directory client with mirror failover and caching; locale-aware sorting and search |
| `Packages/StreamKit` | Player: ICY metadata, reconnects, sleep timer, Now Playing; playlist resolver |
| `Packages/FeedKit` | RSS and Podcasting 2.0 parsing, schedules (ICS and JSON), playlist formats |
| `Packages/Persistence` | SwiftData models and the library store |
| `Packages/DesignSystem` | Theme, glass controls and shared components |
| `AppTests`, `UITests` | App unit tests (Swift Testing) and UI smoke tests (XCTest) |

Architecture notes are in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md); decisions are in [DECISIONS.md](DECISIONS.md).

## Licence

Copyright (C) 2026 Meltemi Apps.

Glass Radio is free software: you can redistribute it and/or modify it under the terms of the GNU General Public
License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later
version. It is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; see [LICENSE](LICENSE) for
the full text. In short: you may study, change and share the code, but anything you distribute that is based on it
must also be released under the GPL with its source code.

Station data comes from Radio Browser (community-run, public domain data). Town names for
Near Me come from [GeoNames](https://www.geonames.org) under CC BY 4.0. See [DEPENDENCIES.md](DEPENDENCIES.md).

The GPL covers the source code. The "Glass Radio" name, the app icon and the App Store screenshots and
artwork are Meltemi Apps brand assets and are not covered by it: if you publish your own build, please give it a
different name and icon.

Contributions are welcome, see [CONTRIBUTING.md](CONTRIBUTING.md). By contributing you also allow Meltemi Apps to
distribute your contribution in the official Glass Radio apps on the App Store. To report a security problem privately, see
[SECURITY.md](SECURITY.md).
