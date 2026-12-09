import Foundation
#if !os(tvOS)
import EventKit
#endif
import FeedKit
import RadioBrowserKit
import StreamKit
#if !os(tvOS)
import RecordingKit
#endif

/// A recorded show playing, with its Podcasting 2.0 extras.
struct ShowContext {
    var item: FeedItem
    var station: Station
    var chapters: [Chapter] = []
    var transcript: Transcript?
}

extension AppModel {
    /// Plays a recorded show from the station's feed and loads its chapters and transcript.
    func playShow(_ item: FeedItem, from station: Station) {
        guard let url = item.enclosureURL else { return }
        let playable = PlayableStation(id: item.id, name: item.title, streamURL: url,
                                       artworkURL: item.imageURL ?? station.faviconURL, subtitle: station.name,
                                       isOnDemand: true, stationID: station.id)
        currentShow = ShowContext(item: item, station: station)
        player.play(playable)
        playFeedback += 1
        showNowPlaying = true
        Task {
            async let chapters = item.chaptersURL.asyncMap { try? ChaptersParser.parse(data: try await FeedService.data($0)) }
            async let transcript = item.transcriptURL.asyncMap { url -> Transcript? in
                let format = item.transcriptType.flatMap(TranscriptFormat.init(mimeType:)) ?? Self.transcriptFormat(for: url)
                return try? TranscriptParser.parse(data: try await FeedService.data(url), format: format)
            }
            let (c, t) = await (chapters, transcript)
            guard currentShow?.item.id == item.id else { return }
            currentShow?.chapters = (c ?? nil) ?? []
            currentShow?.transcript = t ?? nil
        }
    }

    nonisolated static func transcriptFormat(for url: URL) -> TranscriptFormat {
        switch url.pathExtension.lowercased() {
        case "srt": .srt
        case "vtt": .vtt
        case "json": .json
        case "html", "htm": .html
        default: .plain
        }
    }
}

extension Optional {
    func asyncMap<T>(_ transform: (Wrapped) async throws -> T) async rethrows -> T? {
        guard let self else { return nil }
        return try await transform(self)
    }
}

#if !os(tvOS)
/// Adds shows to the listener's calendar with write-only access (Glass Radio can never read the calendar).
enum CalendarService {
    static func add(slot: WeeklySlot, stationName: String, url: URL) async -> Bool {
        let store = EKEventStore()
        guard (try? await store.requestWriteOnlyAccessToEvents()) == true else { return false }
        let next = slot.occurrence(onOrAfter: Date())
        let event = EKEvent(eventStore: store)
        event.title = slot.title
        event.location = stationName
        event.url = url
        event.notes = String(localized: "On \(stationName). Open in Glass Radio: \(url.absoluteString)")
        event.startDate = next.start
        event.endDate = next.end
        event.timeZone = slot.timeZone
        event.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: nil))
        event.calendar = store.defaultCalendarForNewEvents
        do {
            try store.save(event, span: .futureEvents)
            return true
        } catch {
            return false
        }
    }
}
#endif

#if !os(tvOS)
extension AppModel {
    /// Plays a cloud recording from AsBroadcast (fetching a fresh link if the old one has run out).
    func playRecording(_ item: Recording) {
        Task {
            guard let ready = await recording.playable(item), let url = ready.playbackURL else { return }
            let saved = library.saved(ready.station.id)?.station
            let name = ready.title ?? ready.station.name ?? saved?.name ?? String(localized: "Recording")
            let subtitle = [ready.station.name ?? saved?.name, ready.start.formatted(.dateTime.weekday().day().month().hour().minute())]
                .compactMap { $0 }.joined(separator: " · ")
            let playable = PlayableStation(id: "asb-\(ready.id)", name: name, streamURL: url, artworkURL: saved?.faviconURL,
                                           subtitle: subtitle, isOnDemand: true, stationID: ready.station.id)
            currentShow = nil
            player.play(playable)
            playFeedback += 1
            showNowPlaying = true
        }
    }
}
#endif
