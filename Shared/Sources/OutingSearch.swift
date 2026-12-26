import CoreLocation
import Foundation
import InglenookCore
import MapKit

/// Asks Apple Maps for places of one kind near the family's area. MapKit makes the request itself, as
/// for travel times (rule 1): Apple gets the area and a word such as "castle", and nothing of who is
/// going. Each search is a line in the Sent log.
@MainActor
enum OutingSearch {
    /// The most kept from one search.
    static let most = 4

    static func places(_ kind: OutingKind, near area: GeoPoint, metres: Double, isUITest: Bool) async throws -> [OutingPlace] {
        // UI tests never reach Apple: two invented places of each kind.
        if isUITest {
            return ["Sample", "Thornby"].map { OutingPlace(name: "\($0) \(kind.label.lowercased())", kind: kind, point: area) }
        }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = kind.search
        request.resultTypes = .pointOfInterest
        request.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: area.latitude, longitude: area.longitude),
                                            latitudinalMeters: metres * 2, longitudinalMeters: metres * 2)
        let found = try await MKLocalSearch(request: request).start()
        let centre = CLLocation(latitude: area.latitude, longitude: area.longitude)
        return found.mapItems
            .filter { $0.location.distance(from: centre) <= metres }
            .prefix(most)
            .compactMap { item in
                guard let name = item.name, !name.isEmpty else { return nil }
                let coordinate = item.location.coordinate
                return OutingPlace(name: name, kind: kind, point: GeoPoint(latitude: coordinate.latitude, longitude: coordinate.longitude))
            }
    }
}
