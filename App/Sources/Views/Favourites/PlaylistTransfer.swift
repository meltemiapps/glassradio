import Foundation
import SwiftUI
import UniformTypeIdentifiers
import CoreTransferable
import FeedKit
import RadioBrowserKit

nonisolated extension UTType {
    static let opmlList = UTType(importedAs: "org.opml.opml", conformingTo: .xml)
    static let plsList = UTType(importedAs: "com.meltemiapps.glassradio.pls", conformingTo: .plainText)
}

nonisolated extension PlaylistFormat {
    var contentType: UTType {
        switch self {
        case .m3u: .m3uPlaylist
        case .pls: .plsList
        case .opml: .opmlList
        case .json: .json
        }
    }
    var label: String {
        switch self {
        case .m3u: "M3U"
        case .pls: "PLS"
        case .opml: "OPML"
        case .json: "JSON"
        }
    }
    static let importTypes: [UTType] = [.m3uPlaylist, .plsList, .opmlList, .json, .xml, .plainText]
}

/// Converting between directory stations and playlist entries.
nonisolated enum StationPlaylist {
    static func entry(_ s: Station) -> PlaylistEntry {
        PlaylistEntry(name: s.name, streamURL: s.streamURL, homepage: s.homepage, faviconURL: s.faviconURL, stationUUID: s.id,
                      countryCode: s.countryCode.isEmpty ? nil : s.countryCode, language: s.languages.first, tags: s.tags)
    }

    /// Imported entries keep their directory ID when they have one; others get a stable ID from their stream URL.
    static func station(_ e: PlaylistEntry) -> Station {
        let id = e.stationUUID ?? "import-" + stableHash(e.streamURL.absoluteString)
        return Station(id: id, name: e.name, streamURL: e.streamURL, homepage: e.homepage, faviconURL: e.faviconURL, tags: e.tags,
                       countryCode: e.countryCode ?? "", languages: e.language.map { [$0] } ?? [])
    }

    static func stableHash(_ s: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in s.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return String(hash, radix: 16)
    }

    static func decode(_ data: Data, fileExtension: String) throws -> [Station] {
        let format = PlaylistFormat(fileExtension: fileExtension) ?? PlaylistCodec.detectFormat(data)
        guard let format else { throw PlaylistError.malformed("unknown format") }
        return try PlaylistCodec.decode(data, format: format).map(station)
    }
}

/// A station list as a file, for ShareLink and the share sheet.
struct PlaylistFile: Transferable {
    var title: String
    var stations: [Station]
    var format: PlaylistFormat

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .m3uPlaylist) { file in try file.write(.m3u) }
            .exportingCondition { $0.format == .m3u }
        FileRepresentation(exportedContentType: .opmlList) { file in try file.write(.opml) }
            .exportingCondition { $0.format == .opml }
        FileRepresentation(exportedContentType: .plsList) { file in try file.write(.pls) }
            .exportingCondition { $0.format == .pls }
        FileRepresentation(exportedContentType: .json) { file in try file.write(.json) }
            .exportingCondition { $0.format == .json }
    }

    func write(_ format: PlaylistFormat) throws -> SentTransferredFile {
        let data = try PlaylistCodec.encode(stations.map(StationPlaylist.entry), format: format, title: title)
        let safe = title.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined(separator: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safe.isEmpty ? "Glass Radio" : safe).\(format.fileExtension)")
        try data.write(to: url, options: .atomic)
        return SentTransferredFile(url)
    }
}

/// "Share as" menu for a list of stations.
struct ShareListMenu: View {
    let title: String
    let stations: [Station]
    var body: some View {
        Menu {
            ForEach(PlaylistFormat.allCases, id: \.self) { format in
                ShareLink(item: PlaylistFile(title: title, stations: stations, format: format),
                          preview: SharePreview(Text(verbatim: "\(title).\(format.fileExtension)"), image: Image(systemName: "music.note.list"))) {
                    Text("Share as \(format.label)")
                }
            }
        } label: {
            Label("Share List", systemImage: "square.and.arrow.up")
        }
        .disabled(stations.isEmpty)
        .accessibilityIdentifier("share-list")
    }
}
