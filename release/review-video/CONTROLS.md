# Glass Radio: where each control is (iPhone)

Read from the SwiftUI source (`App/Sources`). Labels are the English (UK) strings. On iPhone the app has four tabs at
the bottom: **Discover**, **Favourites**, **Schedule** and **Search** (the magnifying glass on its own at the right).
iPad and Mac use a sidebar with the same sections instead.

## Search
- Tap the **Search** tab (magnifying glass, bottom right). The field reads "Stations, places, languages, genres".
- Type at least 2 letters. Results are grouped: **Countries**, **Regions and towns**, **Languages**, **Genres**, **Stations**.
- In a station row: the round **play** button plays it, the **heart** saves it, tapping the name opens the station page.
- Example: "jazz" gives a Genres chip and Stations. "Thessaloniki" gives a **Regions and towns** row "Thessaloniki"
  (opens the station list for that place) and stations with that name.

## Add show with a reminder (and the notification prompt)
1. Open a station page (tap a station's name anywhere).
2. Scroll down to the **Schedule** heading and tap **+ Add show** at its right.
3. The **Add Show** sheet opens: type the **Show name** (required, Save stays grey until it is filled), optionally Host,
   then **Day**, **Starts**, **Length**, **Station time zone**.
4. Set **Reminder** (default is **None**; choose "When it starts" or 5/10/15/30/60 minutes before).
5. Tap **Save** (top right).
- **Notification permission** is requested only at this moment: on Save, and only if Reminder is not "None", and only
  the first time. If you leave Reminder at None, no prompt appears.
- The show then appears in the **Schedule** tab, grouped by day ("On now" at the top if it is on air).
- The same sheet has **Add to Calendar** (write-only calendar access; asks for calendar permission when tapped).

## "Show Latin readings of names" and station-name language
- **Discover** tab > **gear** icon (top right, "Settings") > section **Look** > toggle **Show Latin readings of names**.
  It is ON by default. When on, station names in another script (Greek, Cyrillic…) get a small Latin reading under
  the name in lists and on the station page. Tap **Done** to close Settings.
- There is **no separate in-app setting for the station-name language**. Station names are shown as the station
  itself lists them. In the same Settings screen, the **Language** row (globe icon, near the bottom next to Privacy)
  opens the iPhone Settings app page for Glass Radio, where iOS lets you pick the app's language (English, Greek,
  Mexican Spanish). That changes the app's own words, country and language names, not the stations' names.

## Near Me (and the location prompt)
- **Discover** tab > scroll down to **Browse** > tap the **Near Me** tile (first tile, teal location arrow).
  (There is no separate "Browse" screen on iPhone; Browse is a section of Discover.)
- The Near Me page shows "Find stations near you" and a button **Find Stations Near Me**.
- **Location permission** is requested only when you tap that button, and only the first time ("When in use",
  approximate). The location is matched to a town on the device; the page then lists **In <town>**, **In <region>**
  and **Popular in <country>**.
- If location was refused, the page shows "Location is off for Glass Radio" with **Open Settings** and **Browse countries**.

## Background audio, Now Playing and lock-screen controls
- Background audio is on (`UIBackgroundModes: audio`, audio session category `.playback`), so a station keeps
  playing after you leave the app or lock the phone.
- While playing, a **mini player** sits above the tab bar. Tap it to open **Now Playing** (song title when the station
  sends one, sleep timer, AirPlay, share).
- Lock screen / Control Centre: the app publishes Now Playing info (station name, song, artwork, "live") and handles
  play, pause, next and previous (next/previous step through your Favourites).

## Live Activity
- Starts automatically when a station starts playing (no button). It shows on the Lock Screen and in the Dynamic
  Island with the station name, play state, song and sleep timer, and ends when playback stops.
- It is only shown if Live Activities are allowed for Glass Radio (iPhone Settings > Glass Radio > Live Activities,
  on by default).

## What the simulator recording showed (clip2.mp4, iPhone 17 Pro simulator, iOS 27.2)
- The first time a station plays and the phone is locked, iOS asks **"Allow Live Activities from Glass Radio?"** on the
  Lock Screen, right under the Live Activity. Tap **Allow**.
- The Live Activity (station name, place, level meter) shows on the Lock Screen. It has no buttons of its own.
- The simulator did **not** show the system Now Playing media controls (play/pause) on the Lock Screen, so pause and
  resume from the Lock Screen could not be recorded. On a real iPhone they appear above the Live Activity; record that
  part on the device.
- Some directory streams refuse to play (for example "101 SMOOTH JAZZ" returns 401); the mini player then says
  "The station isn't answering". The video plays the next result instead.
- The **Language** row opened the Settings app on a blank page in the simulator; it shows the language list on a device.

Files: `ReviewVideoTests.swift` is the UI test that drove the recording (appended to `UITests/` in a scratch copy of the
project, not in the project itself). `clip2-raw.mp4` is the untrimmed recording.
