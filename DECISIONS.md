# Decisions

Newest last. Each entry: what, why.

1. **No RadioDemo found.** `DEMO_PATH` (`/Volumes/P310-01/Developer/GlassRadio/RadioDemo`) did not exist and Spotlight finds no
   "RadioDemo" or "OpenRadio" project anywhere on this Mac. Akroasi (same family, shipped) is used as the approved visual
   reference instead: its Theme, backdrop, card rows, glass controls and pill picker.
2. **Colour: Akroasi wins.** Akroasi's shipped palette differs from the brief's sapphire tokens. Per section 1, Akroasi's values
   are used: backdrop `#1A2D3C → #0F1A24` with a `#2E5A6A` glow, accent `#5CC8C8` (ink `#0F1C26` on it), secondary text
   `#A6B7C3`, solid surface `#16263A`. All colours live in `DesignSystem.Theme`, so a switch to the sapphire tokens is a one-file
   change. The brief's sapphire values are kept as `Theme.sapphire*` constants, unused, for that purpose.
3. **Signing without the App Store Connect API key.** CONFIG had placeholders for Team ID, Key ID, Issuer ID and key path, and no
   `.p8` exists on this Mac. Team ID `YOUR_TEAM_ID` comes from Akroasi's git-ignored `Config/Local.xcconfig` (the user's own team).
   Archive and upload use the Xcode account that is signed in on this Mac (`-allowProvisioningUpdates`, no `-authenticationKey*`),
   the same way Akroasi shipped. Steps that need the API (processing status, internal group) are in NEEDS_HUMAN.md.
4. **Project generation:** XcodeGen (`project.yml`), as in Akroasi. The `.xcodeproj` is generated and git-ignored.
5. **Simulators:** none existed on this Mac. Created one iPhone 17 Pro and one iPad Pro 13-inch (M5) on iOS 27.2 (the newest
   runtime), because the brief asks for them. They are reused for every run and shut down afterwards.
