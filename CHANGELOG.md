# Changelog

## 1.1.0 (unreleased)

- **Live captions.** On iPhone, iPad and Mac, the captions button on Now Playing shows what is being said on air,
  transcribed on the device (SpeechAnalyzer) in the station's language when supported (English, Greek, Spanish and
  more), otherwise in yours. While captions are on, the app opens a second copy of the stream to transcribe (MP3 and
  AAC from Shoutcast and Icecast, and HLS such as BBC News), so the player is never interrupted; captions can run a few
  seconds ahead of or behind what you hear. Nothing is sent anywhere; Apple downloads the speech model once. A station
  that can't be read (encrypted HLS, for instance) says so after a few seconds. Greek uses Apple's dictation model, since
  the newer speech model has no Greek yet; a menu on the captions panel picks the language when a station's is wrong.
- **Apple Watch.** A watch app that works as a remote for the iPhone: what is playing, play and pause, previous and next
  favourite, and a list of favourites to start. WatchConnectivity between your own devices only.
- **CarPlay (waiting for Apple).** Favourites and Recently Played lists and the Now Playing screen. Cars show it once
  Apple grants the CarPlay audio entitlement; the simulator build carries it for testing.
- **Siri.** More ways to ask: "Play <station> on Glass Radio", "Listen to <station> on Glass Radio", "Put on <station>
  in Glass Radio", in English, Greek and Spanish. Siri learns the names of your saved stations as you save them.
- **Apple TV: flowing-glass wallpaper.** The Apple TV app now sits on a blue liquid-glass wallpaper under a soft
  dark veil (darker on Settings so small text stays readable). The Light look and Reduce Transparency keep the plain
  background.
- **Apple TV.** A tvOS app in the same App Store record (same bundle ID): Discover shelves, Browse by country, region or
  town, language and genre, Favourites and your categories, Search (keyboard, dictation or iPhone keyboard), a full-screen
  Now Playing with sleep timer, station pages with shows, people and contacts, and recorded shows with chapters,
  transcripts and credits. Blue Liquid Glass look with focus lift for the Siri Remote; Play/Pause works on every screen.
  iCloud sync is on by default on Apple TV when the TV is signed in to iCloud. Not on TV: Near Me, reminders, alarms,
  calendar, widgets, Live Activity, sharing and editing.

## 1.0.0 (9 December 2026)

Build 202612090345. iPhone and iPad: approved and released on the App Store on 9 December 2026
(https://apps.apple.com/app/glass-radio/id6844295223). Mac: submitted for review the same day.

First release for iPhone, iPad and Mac: universal search and browse, Near Me, favourites and categories with import and
export, playback with live titles and sleep timer, station profiles with people and schedules, reminders, calendar and
wake alarms, Podcasting 2.0 shows, widgets, Live Activity, Siri and Shortcuts, Mac menu bar player. English (U.K.),
Greek and Spanish (Mexico).
