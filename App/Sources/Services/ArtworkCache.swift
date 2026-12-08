import Foundation
import ImageIO
import UniformTypeIdentifiers
import RadioBrowserKit

/// Station icons for the lock screen and widgets. Fetched with the same private session as the directory (no cookies,
/// no identifiers), kept in memory, and copied small into the App Group for widgets.
actor ArtworkCache {
    static let shared = ArtworkCache()
    private var memory: [URL: Data] = [:]
    private let session = URLSession.privacySession(timeout: 10)

    func data(for url: URL?) async -> Data? {
        guard let original = url, original.scheme == "https" || original.scheme == "http" else { return nil }
        if let cached = memory[original] { return cached }
        // App Transport Security allows plain HTTP for audio only. Logos are fetched over HTTPS; most station sites
        // serve both, and the monogram stands in for the rest.
        var parts = URLComponents(url: original, resolvingAgainstBaseURL: false)
        parts?.scheme = "https"
        guard let url = parts?.url else { return nil }
        var request = URLRequest(url: url)
        request.setValue("GlassRadio/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false,
              data.count < 4_000_000, CGImageSourceCreateWithData(data as CFData, nil) != nil else { return nil }
        memory[original] = data
        return data
    }

    /// Saves a 128 px PNG of the station's icon into the App Group, where widgets can read it.
    func storeWidgetIcon(for station: Station) async {
        guard let target = WidgetSnapshot.iconURL(for: station.id),
              !FileManager.default.fileExists(atPath: target.path()),
              let data = await data(for: station.faviconURL),
              let png = Self.thumbnailPNG(data, maxPixels: 128) else { return }
        try? png.write(to: target, options: .atomic)
    }

    static func thumbnailPNG(_ data: Data, maxPixels: Int) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                kCGImageSourceCreateThumbnailWithTransform: true
              ] as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }
}
