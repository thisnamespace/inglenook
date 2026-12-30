import CoreLocation
import Foundation
import InglenookCore
import MapKit

/// A place Apple Maps found, with its own page if Apple has one. The page is only ever opened by a tap.
struct FoundPlace {
    let place: OutingPlace
    var site: URL?
}

/// Asks Apple Maps for places of one kind near the family's area. MapKit makes the request itself, as
/// for travel times (rule 1): Apple gets the area and a word such as "castle", and nothing of who is
/// going. Each search is a line in the Sent log.
@MainActor
enum OutingSearch {
    /// The most kept from one search.
    static let most = 4

    static func places(_ kind: OutingKind, near area: GeoPoint, metres: Double, isUITest: Bool) async throws -> [FoundPlace] {
        // UI tests never reach Apple: two invented places of each kind.
        if isUITest {
            return ["Sample", "Thornby"].map { name in
                FoundPlace(place: OutingPlace(name: "\(name) \(kind.label.lowercased())", kind: kind, point: area), site: URL(string: "https://www.\(name.lowercased()).example"))
            }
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
                let place = OutingPlace(name: name, kind: kind, point: GeoPoint(latitude: coordinate.latitude, longitude: coordinate.longitude))
                return FoundPlace(place: place, site: item.url.flatMap { ShopAddress.safe($0.absoluteString) })
            }
    }

    /// One look round a place, for car parks and somewhere to eat together. Apple gets the place's position and
    /// those kinds, and nothing else.
    static func near(_ place: OutingPlace, isUITest: Bool) async throws -> [NearPlace] {
        guard let point = place.point else { return [] }
        if isUITest {
            let found: [(String, NearPlace.Sort, Double)] = [("\(place.name) car park", .parking, 0.001), ("Mill Field", .parking, 0.003),
                                                              ("The Corner Cafe", .food, 0.002), ("Bramble Kitchen", .food, 0.005)]
            return found.compactMap { name, sort, north in
                GeoPoint(latitude: point.latitude + north, longitude: point.longitude).map { NearPlace(name: name, sort: sort, point: $0, near: place) }
            }
        }
        let request = MKLocalPointsOfInterestRequest(center: CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude), radius: 1_500)
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: [.parking, .cafe, .restaurant, .bakery])
        let found = try await MKLocalSearch(request: request).start()
        return found.mapItems.compactMap { item in
            let coordinate = item.location.coordinate
            guard let name = item.name, !name.isEmpty, let kind = item.pointOfInterestCategory,
                  let at = GeoPoint(latitude: coordinate.latitude, longitude: coordinate.longitude) else { return nil }
            return NearPlace(name: name, sort: kind == .parking ? .parking : .food, point: at, near: place)
        }
    }
}
