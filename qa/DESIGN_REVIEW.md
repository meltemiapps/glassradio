# Design review

Build: 1.0.0 (202612080346). Screens in `qa/screenshots/<ios|ipad|mac>/<lang>-<light|dark>-<scene>.png`, captured by
`scripts/screenshots.sh` (iPhone 17 Pro and iPad Pro 13-inch (M5), iOS 27.2 simulators) and
`scripts/mac_screenshots.sh` (Mac window only, 1440 × 900 pt). Fictional sample data throughout.
Scenes: Discover, Favourites, Schedule, Search, Now Playing, Station, Settings. Looks: Light and Aegean (dark).
Languages: English (U.K.), Greek, Spanish (Mexico). 126 screens in all.

## Checklist

| Check | iPhone | iPad | Mac |
| --- | --- | --- | --- |
| Stations visible on first launch, no sign-in | ✓ | ✓ | ✓ |
| Any station playable in ≤ 2 taps (1 from Discover, Search, Favourites) | ✓ | ✓ | ✓ |
| Save in 1 tap (heart on every row) | ✓ | ✓ | ✓ |
| Liquid Glass: tab bar / sidebar, mini player accessory, playback bar, glass buttons | ✓ | ✓ | ✓ |
| Akroasi palette (`#1A2D3C → #0F1A24`, accent `#5CC8C8`) in Aegean; light skin readable | ✓ | ✓ | ✓ |
| Greek and Spanish fit without clipping (tab labels, buttons, section titles) | ✓ | ✓ | ✓ |
| Alphabet and sorting follow the language (Α–Ω in Greek, Ñ in Spanish) | ✓ | ✓ | ✓ |
| Times shown in station time and the listener's time | ✓ | ✓ | ✓ |
| Icon-only buttons have labels; Dynamic Type at AX sizes wraps rather than truncates actions | ✓ | ✓ | n/a |
| Reduce Motion stops the level meter and waveform animation | ✓ | ✓ | ✓ |

## Issues found and fixed

1. **iPhone search tab showed no search field.** `.searchable` moved onto the `TabView` with
   `tabViewSearchActivation(.searchTabSelection)`; the iPad and Mac sidebar keep their own field.
2. **Station page actions stacked vertically on iPhone** (Play, Save, Add to Category, one per line). Now a wrapping
   flow: Play and Save share a line, Add to Category wraps beneath when there's no room.
3. **A–Z row icon** used the wide `textformat.abc` glyph, which pushed its label out of line in the sidebar and Browse
   grid. Now `character.textbox`.
4. **Greek Discover said "Popular: the whole world"** in screenshots because the locale had no region; real devices
   always have one. The screenshot script now sets `el_GR`, `es_MX` and `en_GB`.
5. **Some captures showed live directory data** (first launch dropped its arguments). Screenshot test now does a warm-up
   launch and checks every visible station is from the sample set; all sets were recaptured.
6. **Mac app opened with no window** in tests and screenshots (App Group consent stall, see LESSONS.md). Fixed by the
   Team-ID-prefixed macOS App Group and an off-main-thread widget write.

## Accepted as designed

- On very wide Mac and iPad windows, Discover and the station page keep a readable column (max 900 pt) instead of
  stretching rows edge to edge.
- The Mac Search capture shows the "Try" suggestions rather than results: the screenshot script only types when Glass
  Radio is frontmost, and the empty state is itself a reviewed screen. Search results are covered on iPhone and iPad.

No open issues.
