# Progress

Re-read this first after a restart. Newest state at the top of each section.

## Current phase
Slice 2: app target (project skeleton, design system wired, Discover/Search/playback).

## Done (green)
- Preflight: SSD APFS and writable, build folders on the SSD, Spotlight excluded.
- LESSONS.md, DECISIONS.md, NEEDS_HUMAN.md started.
- Packages, each `swift test` green with zero warnings:
  - RadioBrowserKit: 18 tests (decoding, mirror failover, cache, locale sorting el/en-GB/es-MX, transliteration).
  - StreamKit: 16 tests (ICY parsing, demuxer, backoff, PLS/M3U, local test server: MP3, AAC, ICY titles, drop/reconnect, give-up).
  - FeedKit: 53 tests (Podcasting 2.0, RSS/Atom/Mastodon, schedules with DST, ICS, schedule JSON, playlists).
  - Persistence: 8 tests (favourites, categories, smart groups, recents, undo).
  - DesignSystem: compiles (no tests; previews).

## Next action
Write the app target (App/Sources), Shared, Widgets; `xcodegen generate`; build iOS Simulator and macOS.

## Commands
- Package tests: `swift test --package-path Packages/X --scratch-path build/spm-x`
- App build: `scripts/build.sh` (iOS Simulator + macOS) — to be written.
