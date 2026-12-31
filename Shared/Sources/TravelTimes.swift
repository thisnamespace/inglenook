import CoreLocation
import Foundation
import InglenookCore
import MapKit

/// Asks Apple Maps how long a journey takes. MapKit makes the request itself, as Apple Maps does,
/// so it isn't a `NetworkGuard` host: rule 1 names Apple Maps as one of Apple's channels, used only
/// while the user has Travel times on. Apple gets the start and end of each journey. Each lookup is
/// listed in the Sent log as "Apple Maps", with the time and no places.
@MainActor
final class TravelTimes {
    enum TravelError: LocalizedError {
        case notFound
        var errorDescription: String? { "Apple Maps couldn't find that place." }
    }

    private let isUITest: Bool

    init(isUITest: Bool) {
        self.isUITest = isUITest
    }

    /// How many seconds the journey takes, arriving by `arriving`.
    func seconds(from origin: GeoPoint, to destination: JourneyDestination, by mode: TravelMode, arriving: Date) async throws -> TimeInterval {
        // UI tests never reach Apple: every journey takes 20 minutes.
        if isUITest { return 20 * 60 }
        let start = CLLocation(latitude: origin.latitude, longitude: origin.longitude)
        let end: MKMapItem
        if let point = destination.point {
            end = MKMapItem(location: CLLocation(latitude: point.latitude, longitude: point.longitude), address: nil)
        } else {
            // Near the start, so "High Street" finds the one nearby.
            guard let found = try await place(named: destination.name, near: origin) else { throw TravelError.notFound }
            end = found
        }
        let request = MKDirections.Request()
        request.source = MKMapItem(location: start, address: nil)
        request.destination = end
        request.transportType = Self.transportType(mode)
        request.arrivalDate = arriving
        let response = try await MKDirections(request: request).calculateETA()
        return response.expectedTravelTime
    }

    /// Where a typed address is, for saving home.
    func point(for address: String, near: GeoPoint?) async throws -> GeoPoint {
        if isUITest { return GeoPoint(latitude: 51.4613, longitude: -0.1156)! }
        guard let item = try await place(named: address, near: near) else { throw TravelError.notFound }
        let coordinate = item.location.coordinate
        guard let point = GeoPoint(latitude: coordinate.latitude, longitude: coordinate.longitude) else { throw TravelError.notFound }
        return point
    }

    private func place(named name: String, near: GeoPoint?) async throws -> MKMapItem? {
        guard let request = MKGeocodingRequest(addressString: name) else { return nil }
        if let near {
            request.region = MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: near.latitude, longitude: near.longitude),
                latitudinalMeters: 50_000, longitudinalMeters: 50_000)
        }
        return try await request.mapItems.first
    }

    static func transportType(_ mode: TravelMode) -> MKDirectionsTransportType {
        switch mode {
        case .transit: .transit
        case .driving: .automobile
        case .walking: .walking
        case .cycling: .cycling
        }
    }
}

/// Where this device is, once, while Inglenook is open. Asked for only when Travel times is on and
/// starts from where you are, or as something that looks near home is switched on with nobody having said
/// where home is, and only "while using the app". Never stored.
@MainActor
final class LocationFinder: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var waiting: [CheckedContinuation<GeoPoint?, Never>] = []
    private var authorising: [CheckedContinuation<Void, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
        // A few hundred metres is enough for a journey time.
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    var denied: Bool {
        let status = manager.authorizationStatus
        return status == .denied || status == .restricted
    }

    /// iOS's one question about where this device is, the first time. Finds nothing by itself.
    /// Whether where this device is may be read, without asking.
    var isAllowed: Bool { Self.allowed(manager.authorizationStatus) }

    func allow() async -> Bool {
        if manager.authorizationStatus == .notDetermined {
            await PermissionPrompt.shared.ask(willShow: true) {
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    authorising.append(continuation)
                    manager.requestWhenInUseAuthorization()
                }
            }
        }
        return Self.allowed(manager.authorizationStatus)
    }

    func current() async -> GeoPoint? {
        guard await allow() else { return nil }
        return await withCheckedContinuation { continuation in
            waiting.append(continuation)
            if waiting.count == 1 { manager.requestLocation() }
        }
    }

    private static func allowed(_ status: CLAuthorizationStatus) -> Bool {
        #if os(iOS)
        status == .authorizedWhenInUse || status == .authorizedAlways
        #else
        status == .authorized || status == .authorizedAlways
        #endif
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            guard status != .notDetermined else { return }
            let resumed = self.authorising
            self.authorising = []
            resumed.forEach { $0.resume() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let point = locations.last.flatMap { GeoPoint(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude) }
        Task { @MainActor in self.finish(point) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(nil) }
    }

    private func finish(_ point: GeoPoint?) {
        let resumed = waiting
        waiting = []
        resumed.forEach { $0.resume(returning: point) }
    }
}
