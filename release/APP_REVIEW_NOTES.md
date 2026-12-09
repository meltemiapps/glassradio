SCREEN RECORDING
A 90-second recording from launch on iPhone is attached. It shows search, playing a station, saving it to a category, the station profile, adding a show reminder, sharing, Now Playing, and Settings › Privacy.

1. PURPOSE AND AUDIENCE
Glass Radio is an internet radio player for iPhone, iPad and Mac. It is for anyone who listens to radio stations online, including people abroad who want to hear stations from home. It is in English (U.K.), Greek and Spanish (Mexico).

2. HOW TO TEST
No account is needed. Location is optional.
1. Open the app. Discover shows stations popular in your region. Tap the play button on any row: it plays at once, with controls in the tab bar (iPhone) or the bar at the bottom (iPad, Mac).
2. Tap the heart on a row to save it. It appears under Favourites and in "Your stations".
3. Search tab: type "jazz" or a country such as "Greece". Results are grouped into stations, countries, regions, languages and genres.
4. Discover › Browse › Countries › pick a country › pick a region. The lists have an alphabet index.
5. Discover › Near Me (optional): allow location once. Your nearest town is found on the device and stations nearby are listed. Declining still lets you browse by country.
6. Open a station. Tap Add to Category › New Category, name it, and save. Then Favourites › Categories.
7. On the station page, tap Edit to add a phone number or social link. Tap Add show to add a weekly show with a reminder (the notification has a Play now button) or add it to Calendar (write-only access).
8. Tap the mini player to open Now Playing: song titles, AirPlay, sleep timer, share.
9. Favourites › ⋯ › Export saves the list as M3U, PLS, OPML or JSON; Import reads them back.
10. Settings › Wake to a Station sets an alarm (AlarmKit on iPhone and iPad) that plays a favourite.
11. Settings › Privacy explains what the app does and doesn't do.
12. On the Mac, the menu bar extra controls playback.
13. Recording (optional, In-App Purchase): open a station and tap Record. A screen explains the feature and what is sent; tap Turn On Recording. Buy Minutes offers three consumable packs (3, 10 and 30 hours of recording). Choose Now or Later and tap Record or Book. Settings › Recording lists recordings (tap one to play it once it has finished) and offers Erase Recordings and Turn Off. In the sandbox, buy a pack with the review sandbox account first.

3. EXTERNAL SERVICES
- Radio Browser (radio-browser.info), a free community directory of stations, provides station search and lists. No API key and no user data are sent; plays are only counted if the user turns that on (off by default).
- Audio streams, feeds and schedules come directly from each station's own public servers.
- AsBroadcast (asbroadcast.co.uk) records stations for the optional Recording feature. Only after the user turns it on, it receives Apple's signed App Transaction for the download (an anonymous identifier; no name, email or device identifier), the stations and times chosen, and the user's minute-pack purchases, which it verifies with Apple. There is no account and no sign-in screen.
- There are no analytics, advertising, crash reporting or AI services.
- Apple frameworks used: SwiftUI, SwiftData (with optional CloudKit sync, off by default), AVFoundation, MediaPlayer, AVKit (AirPlay), WidgetKit, ActivityKit, AppIntents, AlarmKit, UserNotifications, EventKit (write-only), CoreLocation (reduced accuracy, on request only).

4. REGIONAL DIFFERENCES
The app works identically in every region. The region setting only chooses which country's popular stations the first screen shows.

5. REGULATED INDUSTRY / THIRD-PARTY MATERIAL
Live listening: Glass Radio does not host or redistribute any content. Like a web browser, it plays publicly available stations listed in an open directory, streaming each one directly from its broadcaster.
Recording (optional): recordings are made by AsBroadcast for the individual user, kept privately for that user only for 30 days, played back only in the app to that user, and never shared or published. [TO CONFIRM BEFORE SUBMISSION: the basis on which recording is offered (for example licences or broadcaster permissions, and which countries it is available in).]
NSAllowsArbitraryLoadsInMedia is set because many broadcasters still stream over plain HTTP. It applies only to AVFoundation media loading; all other network traffic, including the directory API, uses HTTPS under App Transport Security. The app marks secure streams with "HTTPS" so listeners can see the difference.

No accounts and no user-generated content shared with others. The only In-App Purchases are the optional recording minute packs (consumable).
