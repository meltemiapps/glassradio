import Foundation
import CoreLocation

/// A place from the bundled GeoNames city list (cities over 20,000 people; CC BY 4.0, geonames.org).
nonisolated struct GazetteerPlace: Equatable, Sendable {
    var city: String
    var latitude: Double
    var longitude: Double
    var countryCode: String
    var region: String
}

/// Offline reverse geocoding: the nearest city to a coordinate, found on device. Coordinates never leave the device;
/// only the city, region and country names are used to query the directory.
nonisolated enum Gazetteer {
    static func load(from url: URL?) -> [GazetteerPlace] {
        guard let url, let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { line in
            let f = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard f.count >= 5, let lat = Double(f[1]), let lon = Double(f[2]) else { return nil }
            return GazetteerPlace(city: String(f[0]), latitude: lat, longitude: lon, countryCode: String(f[3]), region: String(f[4]))
        }
    }

    static func nearest(to latitude: Double, _ longitude: Double, in places: [GazetteerPlace]) -> GazetteerPlace? {
        places.min { distance(latitude, longitude, $0.latitude, $0.longitude) < distance(latitude, longitude, $1.latitude, $1.longitude) }
    }

    /// Great-circle distance in kilometres.
    static func distance(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let r = 6371.0, p = Double.pi / 180
        let dLat = (lat2 - lat1) * p, dLon = (lon2 - lon1) * p
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1 * p) * cos(lat2 * p) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(a)))
    }
}

/// Asks for "when in use" location only when the listener taps Near Me, takes one approximate fix, and forgets it.
@MainActor
final class NearMeLocator: NSObject, CLLocationManagerDelegate {
    enum Failure: Error { case denied, unavailable }

    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation, any Error>?
    private var authContinuation: CheckedContinuation<Void, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyReduced
    }

    var isDenied: Bool { [.denied, .restricted].contains(manager.authorizationStatus) }

    func locate() async throws -> CLLocation {
        if manager.authorizationStatus == .notDetermined {
            await withCheckedContinuation { c in
                authContinuation = c
                manager.requestWhenInUseAuthorization()
            }
        }
        guard !isDenied else { throw Failure.denied }
        return try await withCheckedThrowingContinuation { c in
            continuation = c
            manager.requestLocation()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        MainActor.assumeIsolated {
            guard status != .notDetermined else { return }
            authContinuation?.resume()
            authContinuation = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let location = locations.last
        MainActor.assumeIsolated {
            if let location { continuation?.resume(returning: location) } else { continuation?.resume(throwing: Failure.unavailable) }
            continuation = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        MainActor.assumeIsolated {
            continuation?.resume(throwing: (error as? CLError)?.code == .denied ? Failure.denied : Failure.unavailable)
            continuation = nil
        }
    }
}
