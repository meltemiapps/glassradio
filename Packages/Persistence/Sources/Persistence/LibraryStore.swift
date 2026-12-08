import Foundation
import SwiftData
import RadioBrowserKit

/// Everything the UI does to the listener's library, in one place, with Undo for every destructive action.
@MainActor
public final class LibraryStore {
    public let context: ModelContext
    /// Called after every change, so widgets and the menu bar can refresh.
    public var onChange: (() -> Void)?

    public init(context: ModelContext) { self.context = context }

    // MARK: Favourites

    public func favourites() -> [SavedStation] {
        let descriptor = FetchDescriptor<SavedStation>(predicate: #Predicate { $0.isFavourite == true },
                                                       sortBy: [SortDescriptor(\.sortIndex), SortDescriptor(\.savedAt)])
        return (try? context.fetch(descriptor)) ?? []
    }

    public func saved(_ stationID: String) -> SavedStation? {
        var descriptor = FetchDescriptor<SavedStation>(predicate: #Predicate { $0.stationID == stationID })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    public func isFavourite(_ stationID: String) -> Bool { saved(stationID)?.isFavourite ?? false }

    /// The station's saved record, created (not as a favourite) if needed, for profile edits and schedules.
    @discardableResult
    public func record(for station: Station) -> SavedStation {
        if let existing = saved(station.id) { return existing }
        let record = SavedStation(station: station, sortIndex: nextFavouriteIndex())
        record.isFavourite = false
        context.insert(record)
        commit()
        return record
    }

    /// Saves a station as a favourite (at the end of the list). Returns the record.
    @discardableResult
    public func save(_ station: Station) -> SavedStation {
        if let existing = saved(station.id) {
            existing.update(from: station)
            if !existing.isFavourite {
                existing.isFavourite = true
                existing.savedAt = Date()
                existing.sortIndex = nextFavouriteIndex()
            }
            commit()
            return existing
        }
        let record = SavedStation(station: station, sortIndex: nextFavouriteIndex())
        context.insert(record)
        commit()
        return record
    }

    /// Removes a station from favourites and from every category. Profile edits, people and shows are kept.
    @discardableResult
    public func unsave(_ stationID: String) -> LibraryUndo? {
        guard let record = saved(stationID), record.isFavourite else { return nil }
        let memberships = (record.memberships ?? []).compactMap { m -> LibraryUndo.Membership? in
            guard let id = m.category?.categoryID else { return nil }
            return LibraryUndo.Membership(categoryID: id, sortIndex: m.sortIndex)
        }
        let undo = LibraryUndo.unsaved(stationID: stationID, sortIndex: record.sortIndex, savedAt: record.savedAt, memberships: memberships)
        for m in record.memberships ?? [] { context.delete(m) }
        record.isFavourite = false
        commit()
        return undo
    }

    /// Saves or unsaves. Returns the new state and, when unsaved, the Undo.
    @discardableResult
    public func toggleFavourite(_ station: Station) -> (isFavourite: Bool, undo: LibraryUndo?) {
        if isFavourite(station.id) { return (false, unsave(station.id)) }
        save(station)
        return (true, nil)
    }

    public func moveFavourites(fromOffsets source: IndexSet, toOffset destination: Int) {
        var list = favourites()
        list.move(fromOffsets: source, toOffset: destination)
        for (i, record) in list.enumerated() { record.sortIndex = Double(i) }
        commit()
    }

    private func nextFavouriteIndex() -> Double { (favourites().last?.sortIndex ?? -1) + 1 }

    // MARK: Categories

    public func categories() -> [StationCategory] {
        (try? context.fetch(FetchDescriptor<StationCategory>(sortBy: [SortDescriptor(\.sortIndex), SortDescriptor(\.createdAt)]))) ?? []
    }

    public func category(_ id: UUID) -> StationCategory? {
        var d = FetchDescriptor<StationCategory>(predicate: #Predicate { $0.categoryID == id })
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }

    @discardableResult
    public func createCategory(name: String, symbol: String, colorHex: Int) -> StationCategory {
        let category = StationCategory(name: name.trimmingCharacters(in: .whitespacesAndNewlines), symbol: symbol, colorHex: colorHex,
                                       sortIndex: (categories().last?.sortIndex ?? -1) + 1)
        context.insert(category)
        commit()
        return category
    }

    public func update(_ category: StationCategory, name: String, symbol: String, colorHex: Int) {
        category.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        category.symbol = symbol
        category.colorHex = colorHex
        commit()
    }

    @discardableResult
    public func delete(_ category: StationCategory) -> LibraryUndo {
        let undo = LibraryUndo.deletedCategory(id: category.categoryID, name: category.name, symbol: category.symbol,
                                               colorHex: category.colorHex, sortIndex: category.sortIndex,
                                               stationIDs: category.stations.map(\.stationID))
        context.delete(category)
        commit()
        return undo
    }

    public func moveCategories(fromOffsets source: IndexSet, toOffset destination: Int) {
        var list = categories()
        list.move(fromOffsets: source, toOffset: destination)
        for (i, c) in list.enumerated() { c.sortIndex = Double(i) }
        commit()
    }

    /// Adds a station to a category (saving it as a favourite first).
    public func add(_ station: Station, to category: StationCategory) {
        let record = save(station)
        guard !(record.memberships ?? []).contains(where: { $0.category?.categoryID == category.categoryID }) else { return }
        let index = ((category.memberships ?? []).map(\.sortIndex).max() ?? -1) + 1
        let membership = CategoryMembership(station: record, category: category, sortIndex: index)
        context.insert(membership)
        commit()
    }

    public func remove(_ stationID: String, from category: StationCategory) {
        for m in category.memberships ?? [] where m.station?.stationID == stationID { context.delete(m) }
        commit()
    }

    public func isInCategory(_ stationID: String, _ category: StationCategory) -> Bool {
        (category.memberships ?? []).contains { $0.station?.stationID == stationID }
    }

    public func moveStations(in category: StationCategory, fromOffsets source: IndexSet, toOffset destination: Int) {
        var list = (category.memberships ?? []).sorted { $0.sortIndex < $1.sortIndex }
        list.move(fromOffsets: source, toOffset: destination)
        for (i, m) in list.enumerated() { m.sortIndex = Double(i) }
        commit()
    }

    // MARK: Smart groups

    /// Automatic groups of favourites by country, language and genre. A group needs at least two stations.
    public func smartGroups(locale: Locale = .current) -> [SmartGroup] {
        let stations = favourites().compactMap(\.station)
        var groups: [SmartGroup] = []
        let byCountry = Dictionary(grouping: stations.filter { !$0.countryCode.isEmpty }, by: \.countryCode)
        for (code, list) in byCountry where list.count >= 2 {
            let name = DirectoryNames.countryName(code: code, fallback: list[0].country, locale: locale)
            groups.append(SmartGroup(kind: .country, key: code, title: name, stations: list))
        }
        let byLanguage = Dictionary(grouping: stations.filter { !$0.languages.isEmpty }, by: { $0.languages[0] })
        for (language, list) in byLanguage where list.count >= 2 {
            groups.append(SmartGroup(kind: .language, key: language, title: DirectoryNames.languageName(language, locale: locale), stations: list))
        }
        var tagCounts: [String: [Station]] = [:]
        for s in stations { for tag in s.tags.prefix(4) { tagCounts[tag, default: []].append(s) } }
        for (tag, list) in tagCounts where list.count >= 2 {
            groups.append(SmartGroup(kind: .genre, key: tag, title: tag.capitalized(with: locale), stations: list))
        }
        return groups.sorted {
            $0.kind.rawValue != $1.kind.rawValue ? $0.kind.rawValue < $1.kind.rawValue
                : ($0.stations.count != $1.stations.count ? $0.stations.count > $1.stations.count
                   : LocaleSorting.areInIncreasingOrder($0.title, $1.title, locale: locale))
        }
    }

    // MARK: Recently played

    public func recordPlay(_ station: Station, at date: Date = Date()) {
        // Replace an earlier entry for the same station, so the list shows each station once.
        let id = station.id
        let old = (try? context.fetch(FetchDescriptor<RecentPlay>(predicate: #Predicate { $0.stationID == id }))) ?? []
        for o in old { context.delete(o) }
        context.insert(RecentPlay(station: station, playedAt: date))
        // Keep the newest 50.
        // (fetchOffset is not reliable for unsaved inserts, so trim in memory.)
        let all = FetchDescriptor<RecentPlay>(sortBy: [SortDescriptor(\.playedAt, order: .reverse)])
        for extra in ((try? context.fetch(all)) ?? []).dropFirst(50) { context.delete(extra) }
        commit()
    }

    public func recents(limit: Int = 20) -> [Station] {
        var d = FetchDescriptor<RecentPlay>(sortBy: [SortDescriptor(\.playedAt, order: .reverse)])
        d.fetchLimit = limit
        return ((try? context.fetch(d)) ?? []).compactMap(\.station)
    }

    @discardableResult
    public func clearRecents() -> LibraryUndo? {
        let all = (try? context.fetch(FetchDescriptor<RecentPlay>())) ?? []
        guard !all.isEmpty else { return nil }
        let undo = LibraryUndo.clearedRecents(all.compactMap { p in p.snapshot.map { LibraryUndo.Recent(snapshot: $0, playedAt: p.playedAt) } })
        for p in all { context.delete(p) }
        commit()
        return undo
    }

    // MARK: Import

    /// Saves imported stations as favourites, skipping ones already saved. Returns how many were added.
    @discardableResult
    public func importStations(_ stations: [Station], into category: StationCategory? = nil) -> Int {
        var added = 0
        for station in stations {
            if !isFavourite(station.id) { added += 1 }
            if let category { add(station, to: category) } else { save(station) }
        }
        return added
    }

    // MARK: Undo

    public func undo(_ action: LibraryUndo) {
        switch action {
        case let .unsaved(stationID, sortIndex, savedAt, memberships):
            guard let record = saved(stationID) else { return }
            record.isFavourite = true
            record.sortIndex = sortIndex
            record.savedAt = savedAt
            for m in memberships {
                if let category = category(m.categoryID) {
                    context.insert(CategoryMembership(station: record, category: category, sortIndex: m.sortIndex))
                }
            }
        case let .deletedCategory(id, name, symbol, colorHex, sortIndex, stationIDs):
            let category = StationCategory(name: name, symbol: symbol, colorHex: colorHex, sortIndex: sortIndex)
            category.categoryID = id
            context.insert(category)
            for (i, sid) in stationIDs.enumerated() {
                if let record = saved(sid) { context.insert(CategoryMembership(station: record, category: category, sortIndex: Double(i))) }
            }
        case let .clearedRecents(items):
            for item in items {
                if let station = try? JSONDecoder().decode(Station.self, from: item.snapshot) {
                    context.insert(RecentPlay(station: station, playedAt: item.playedAt))
                }
            }
        case let .deletedShow(snapshot):
            guard let record = saved(snapshot.stationID) else { return }
            let show = ScheduledShow(title: snapshot.title, weekday: snapshot.weekday, startMinute: snapshot.startMinute,
                                     durationMinutes: snapshot.durationMinutes, timeZoneID: snapshot.timeZoneID)
            show.showID = snapshot.id
            show.host = snapshot.host
            show.summary = snapshot.summary
            show.reminderMinutes = snapshot.reminderMinutes
            show.station = record
            context.insert(show)
        case let .deletedPerson(stationID, name, role, photo, email, phone, links, notes):
            guard let record = saved(stationID) else { return }
            let p = PersonProfile(name: name, role: role)
            p.photoURLString = photo; p.email = email; p.phone = phone; p.linksText = links; p.notes = notes
            p.station = record
            context.insert(p)
        case let .deletedAlarm(hour, minute, mask, stationID, stationName):
            context.insert(WakeAlarm(hour: hour, minute: minute, weekdayMask: mask, stationID: stationID, stationName: stationName))
        }
        commit()
    }

    // MARK: Shows, people, alarms

    @discardableResult
    public func delete(_ show: ScheduledShow) -> LibraryUndo? {
        guard let stationID = show.station?.stationID else { context.delete(show); commit(); return nil }
        let undo = LibraryUndo.deletedShow(.init(id: show.showID, stationID: stationID, title: show.title, weekday: show.weekday,
                                                 startMinute: show.startMinute, durationMinutes: show.durationMinutes,
                                                 timeZoneID: show.timeZoneID, host: show.host, summary: show.summary,
                                                 reminderMinutes: show.reminderMinutes))
        context.delete(show)
        commit()
        return undo
    }

    @discardableResult
    public func delete(_ person: PersonProfile) -> LibraryUndo? {
        let undo = person.station.map { LibraryUndo.deletedPerson(stationID: $0.stationID, name: person.name, role: person.role,
                                                                  photo: person.photoURLString, email: person.email, phone: person.phone,
                                                                  links: person.linksText, notes: person.notes) }
        context.delete(person)
        commit()
        return undo
    }

    @discardableResult
    public func delete(_ alarm: WakeAlarm) -> LibraryUndo {
        let undo = LibraryUndo.deletedAlarm(hour: alarm.hour, minute: alarm.minute, mask: alarm.weekdayMask,
                                            stationID: alarm.stationID, stationName: alarm.stationName)
        context.delete(alarm)
        commit()
        return undo
    }

    public func allShows() -> [ScheduledShow] {
        (try? context.fetch(FetchDescriptor<ScheduledShow>(sortBy: [SortDescriptor(\.weekday), SortDescriptor(\.startMinute)]))) ?? []
    }

    public func alarms() -> [WakeAlarm] {
        (try? context.fetch(FetchDescriptor<WakeAlarm>(sortBy: [SortDescriptor(\.hour), SortDescriptor(\.minute)]))) ?? []
    }

    public func commit() {
        try? context.save()
        onChange?()
    }
}

/// An automatic group of favourites.
public struct SmartGroup: Identifiable, Hashable, Sendable {
    public enum Kind: Int, Sendable { case country, language, genre }
    public var id: String { "\(kind.rawValue)-\(key)" }
    public var kind: Kind
    public var key: String
    public var title: String
    public var stations: [Station]
}

/// What it takes to reverse a destructive action. Shown as an "Undo" button after the action.
public enum LibraryUndo: Sendable, Equatable {
    public struct Membership: Sendable, Equatable { public var categoryID: UUID; public var sortIndex: Double }
    public struct Recent: Sendable, Equatable { public var snapshot: Data; public var playedAt: Date }
    public struct Show: Sendable, Equatable {
        public var id: UUID; public var stationID: String; public var title: String; public var weekday: Int
        public var startMinute: Int; public var durationMinutes: Int; public var timeZoneID: String
        public var host: String; public var summary: String; public var reminderMinutes: Int
    }

    case unsaved(stationID: String, sortIndex: Double, savedAt: Date, memberships: [Membership])
    case deletedCategory(id: UUID, name: String, symbol: String, colorHex: Int, sortIndex: Double, stationIDs: [String])
    case clearedRecents([Recent])
    case deletedShow(Show)
    case deletedPerson(stationID: String, name: String, role: String, photo: String, email: String, phone: String, links: String, notes: String)
    case deletedAlarm(hour: Int, minute: Int, mask: Int, stationID: String, stationName: String)
}

extension Array {
    /// Same behaviour as SwiftUI's `move(fromOffsets:toOffset:)`, without importing SwiftUI.
    mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.map { self[$0] }
        let before = source.filter { $0 < destination }.count
        for index in source.reversed() { remove(at: index) }
        insert(contentsOf: moving, at: Swift.min(count, Swift.max(0, destination - before)))
    }
}
