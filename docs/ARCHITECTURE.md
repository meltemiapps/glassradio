# Architecture

## Layers

```
App (SwiftUI views, AppModel, services)  ── Widgets (WidgetKit, Live Activity)
        │                                        │
        └──────────── Shared (DeepLink, WidgetSnapshot, RadioActivityAttributes)
        │
Packages: DesignSystem · RadioBrowserKit · StreamKit · FeedKit · Persistence
```

- **AppModel** (`@Observable`, main actor) owns the directory client, the player, the SwiftData container and the library
  store, and exposes the actions views call (`play`, `toggleFavourite`, `handle(DeepLink)` …). Views read it from the
  environment.
- **RadioBrowserClient** is an actor. It resolves mirrors from `all.api.radio-browser.info`, shuffles them, fails over on
  network errors and 5xx, caches responses on disk, and decodes station lists leniently (one bad record never drops a
  page).
- **RadioPlayer** wraps `AVPlayer`: ICY titles from `AVPlayerItemMetadataOutput`, a stall watchdog with backoff
  reconnect, Now Playing info and remote commands, a fading sleep timer, and on-demand playback for recorded shows.
- **Persistence** holds SwiftData models that are CloudKit-compatible (every property has a default, relationships are
  optional), so iCloud sync is a container option, not a migration.
- **Widgets** never touch SwiftData: the app writes a small JSON snapshot (favourites, now playing) and icons into the
  App Group container, and widgets read it.

## Concurrency

Swift 6 strict concurrency, complete checking. The app target uses main-actor default isolation; value types shared with
packages and the widget are `nonisolated`. Long work (network, parsing, gazetteer lookup, file writes) runs in actors or
detached tasks.

## Privacy rules in code

- Directory, feed and schedule requests use `URLSession.privacySession()`: no cookies, a generic user agent. Station logos
  load with SwiftUI's `AsyncImage`, always over HTTPS.
- Location: requested only from Near Me, reduced accuracy, matched offline against `App/Resources/Gazetteer/cities.tsv`.
- Calendar: write-only access.

## Rebuilding the gazetteer

```sh
curl -LO https://download.geonames.org/export/dump/cities15000.zip && unzip cities15000.zip
curl -LO https://download.geonames.org/export/dump/admin1CodesASCII.txt
# keep: name, lat, lon (3 dp), country code, admin-1 name; population ≥ 20,000 → cities.tsv (tab-separated)
```

## Testing

| Suite | Where | What |
| --- | --- | --- |
| Package tests | `swift test` per package | parsing, failover, caching, locale sorting, ICY, reconnect (local stream server), schedules, playlists, library |
| `AppTests` | Swift Testing, app host | deep links, reminders across DST, playlist round trips, gazetteer, localisation completeness |
| `UITests/SmokeTests` | XCUITest, sample data | stations on first launch, play in one tap, save in one tap, search, profile, settings, schedule |
| `UITests/ScreenshotTests` | XCUITest | design-review screenshots (`scripts/screenshots.sh`) |

Debug launch arguments: `-GRSampleData` (offline fictional directory), `-GRSampleLibrary` (ready-made library),
`-GRMuted`, `-GRResetState`, `-GRScene <discover|favourites|schedule|search|nowplaying|station|settings>`.
