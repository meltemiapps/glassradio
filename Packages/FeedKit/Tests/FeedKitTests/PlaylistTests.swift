import Foundation
import Testing
@testable import FeedKit

private let tricky: [PlaylistEntry] = [
    PlaylistEntry(name: "Ράδιο Κυματάκι — Ελληνικά ά, έ & ώ", streamURL: URL(string: "https://stream.example.net/kymataki")!,
                  homepage: URL(string: "https://kymataki.example.org/"), faviconURL: URL(string: "https://kymataki.example.org/i.png"),
                  stationUUID: "66666666-7777-4888-8999-000000000000", countryCode: "GR", language: "greek", tags: ["news", "λαϊκά"]),
    PlaylistEntry(name: "Radio Señal Austral, \"La Noche\" <24h> & más; ñandú 'eco'",
                  streamURL: URL(string: "http://stream.example.org:8000/austral.mp3?sid=1&type=.mp3")!,
                  countryCode: "MX", language: "spanish", tags: ["talk"]),
    PlaylistEntry(name: "Onda Brisa", streamURL: URL(string: "https://hls.example.com/brisa/playlist.m3u8")!),
]

@Suite("Playlists")
struct PlaylistTests {
    @Test(arguments: PlaylistFormat.allCases)
    func roundTrip(_ format: PlaylistFormat) throws {
        let data = try PlaylistCodec.encode(tricky, format: format, title: "Αγαπημένα & Favoritos <1>")
        #expect(PlaylistCodec.detectFormat(data) == format)
        let decoded = try PlaylistCodec.decode(data, format: format)
        #expect(decoded.map(\.name) == tricky.map(\.name))
        #expect(decoded.map(\.streamURL) == tricky.map(\.streamURL))
        switch format {
        case .json:
            #expect(decoded == tricky) // lossless, ids included
        case .opml:
            #expect(decoded.map(\.homepage) == tricky.map(\.homepage))
            #expect(decoded.map(\.faviconURL) == tricky.map(\.faviconURL))
            #expect(decoded.map(\.tags) == tricky.map(\.tags))
        case .m3u:
            #expect(decoded.map(\.faviconURL) == tricky.map(\.faviconURL))
            #expect(decoded.map(\.stationUUID) == tricky.map(\.stationUUID))
            #expect(decoded.map(\.countryCode) == tricky.map(\.countryCode))
            #expect(decoded.map(\.tags) == tricky.map(\.tags))
        case .pls:
            break
        }
    }

    @Test func opmlEscaping() throws {
        let data = try PlaylistCodec.encode(tricky, format: .opml, title: "A & B <c>")
        let xml = String(decoding: data, as: UTF8.self)
        #expect(xml.contains("<opml version=\"2.0\">"))
        #expect(xml.contains("<title>A &amp; B &lt;c&gt;</title>"))
        #expect(xml.contains("&quot;La Noche&quot; &lt;24h&gt; &amp; más"))
        #expect(xml.contains("type=\"audio\""))
        #expect(xml.contains("htmlUrl=\"https://kymataki.example.org/\""))
        #expect(xml.contains("url=\"http://stream.example.org:8000/austral.mp3?sid=1&amp;type=.mp3\""))
    }

    @Test func m3uFixture() throws {
        let data = try Fixture.data("stations.m3u")
        #expect(PlaylistCodec.detectFormat(data) == .m3u)
        let entries = try PlaylistCodec.decode(data, format: .m3u)
        #expect(entries.map(\.name) == ["Radio Señal Austral, \"La Noche\"", "Ράδιο Κυματάκι", "hls.example.com"])
        #expect(entries[0].faviconURL == URL(string: "https://austral.example.org/icon.png"))
        #expect(entries[0].tags == ["News", "Talk"])
        #expect(entries[1].streamURL == URL(string: "http://stream.example.net/kymataki"))
        #expect(entries[2].streamURL == URL(string: "https://hls.example.com/station/playlist.m3u8"))
    }

    @Test func plainURLList() throws {
        let data = Data("https://a.example.com/live\n\nhttp://b.example.org:8000/stream\n".utf8)
        #expect(PlaylistCodec.detectFormat(data) == .m3u)
        let entries = try PlaylistCodec.decode(data, format: .m3u)
        #expect(entries.map(\.name) == ["a.example.com", "b.example.org"])
    }

    @Test func hlsMediaPlaylistIsRejected() throws {
        let data = try Fixture.data("hls-media.m3u8")
        #expect(PlaylistFormat(fileExtension: "m3u8") == .m3u)
        #expect(PlaylistCodec.detectFormat(data) == .m3u)
        #expect(throws: PlaylistError.isMediaPlaylist) { try PlaylistCodec.decode(data, format: .m3u) }
        let master = Data("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=64000\nlow/index.m3u8\n".utf8)
        #expect(throws: PlaylistError.isMediaPlaylist) { try PlaylistCodec.decode(master, format: .m3u) }
    }

    @Test func plsFixture() throws {
        let data = try Fixture.data("stations.pls")
        #expect(PlaylistCodec.detectFormat(data) == .pls)
        let entries = try PlaylistCodec.decode(data, format: .pls)
        #expect(entries.map(\.name) == ["Radio Señal Austral", "stream.example.net"])
        let text = String(decoding: try PlaylistCodec.encode(entries, format: .pls, title: "x"), as: UTF8.self)
        #expect(text.hasPrefix("[playlist]\nFile1=https://stream.example.org/austral.mp3\nTitle1=Radio Señal Austral\nLength1=-1\n"))
        #expect(text.hasSuffix("NumberOfEntries=2\nVersion=2\n"))
    }

    @Test func opmlFixtureFlattensNestedOutlines() throws {
        let data = try Fixture.data("stations.opml")
        #expect(PlaylistCodec.detectFormat(data) == .opml)
        let entries = try PlaylistCodec.decode(data, format: .opml)
        #expect(entries.map(\.name) == ["Ράδιο Κυματάκι", "Harbour Lights Radio", "Radio Señal Austral & Amigos"])
        #expect(entries[0].homepage == URL(string: "https://kymataki.example.org/"))
        #expect(entries[0].tags == ["Greece"])
        #expect(entries[1].tags == ["Greece", "Podcasts"])
        #expect(entries[2].streamURL == URL(string: "https://stream.example.org/austral.mp3"))
    }

    @Test func radioBrowserArray() throws {
        let data = try Fixture.data("radio-browser.json")
        #expect(PlaylistCodec.detectFormat(data) == .json)
        let entries = try PlaylistCodec.decode(data, format: .json)
        #expect(entries.count == 2)
        let austral = entries[0]
        #expect(austral.name == "Radio Señal Austral")
        #expect(austral.streamURL == URL(string: "https://stream.example.org/austral.mp3")) // url_resolved wins
        #expect(austral.homepage == URL(string: "https://austral.example.org/"))
        #expect(austral.faviconURL == URL(string: "https://austral.example.org/icon.png"))
        #expect(austral.stationUUID == "11111111-2222-4333-8444-555555555555")
        #expect(austral.countryCode == "MX")
        #expect(austral.language == "spanish")
        #expect(austral.tags == ["news", "talk", "música"])
        let kymataki = entries[1]
        #expect(kymataki.streamURL == URL(string: "https://stream.example.net/kymataki")) // empty url_resolved
        #expect(kymataki.homepage == nil && kymataki.faviconURL == nil && kymataki.tags.isEmpty)
    }

    @Test func jsonEnvelope() throws {
        let text = String(decoding: try PlaylistCodec.encode(tricky, format: .json, title: "Mine"), as: UTF8.self)
        #expect(text.contains("\"format\" : \"glassradio-stations\""))
        #expect(text.contains("\"version\" : 1"))
        #expect(text.contains("\"title\" : \"Mine\""))
        let minimal = Data(#"{"stations":[{"name":"Solo","streamURL":"https://solo.example.com/live"}]}"#.utf8)
        let entries = try PlaylistCodec.decode(minimal, format: .json)
        #expect(entries.map(\.name) == ["Solo"])
        #expect(entries[0].tags.isEmpty)
    }

    @Test func formatsAndErrors() {
        #expect(PlaylistFormat(fileExtension: ".PLS") == .pls)
        #expect(PlaylistFormat(fileExtension: "xml") == .opml)
        #expect(PlaylistFormat(fileExtension: "mp3") == nil)
        #expect(PlaylistFormat.m3u.mimeType == "audio/x-mpegurl")
        #expect(PlaylistFormat.pls.fileExtension == "pls")
        #expect(PlaylistCodec.detectFormat(Data("hello world".utf8)) == nil)
        #expect(PlaylistCodec.detectFormat(Data("<html><body/></html>".utf8)) == nil)
        #expect(throws: PlaylistError.noEntries) { try PlaylistCodec.decode(Data("#EXTM3U\n".utf8), format: .m3u) }
        #expect(throws: PlaylistError.self) { try PlaylistCodec.decode(Data("<html></html>".utf8), format: .opml) }
        #expect(throws: PlaylistError.self) { try PlaylistCodec.decode(Data("nope".utf8), format: .json) }
    }

    @Test func windows1252PLS() throws {
        var bytes = Array("[playlist]\nFile1=https://a.example.com/s\nTitle1=Se".utf8)
        bytes.append(0xF1) // ñ in Windows-1252
        bytes += Array("al\n".utf8)
        let entries = try PlaylistCodec.decode(Data(bytes), format: .pls)
        #expect(entries.first?.name == "Señal")
    }
}
