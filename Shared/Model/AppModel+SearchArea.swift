import CoreLocation
import Foundation
import InglenookCore
import MapKit

/// Works out the town and the start of the postcode for a search "near me" (Michael, 26 Dec 2026).
/// Off until chosen in Settings, Connections, Web search. Apple Maps is asked which town a point is in,
/// with the point rounded to about a kilometre first, and the brain is told only the words chosen.
extension AppModel {
    enum AreaProblem: LocalizedError {
        case noLocation(denied: Bool)
        case unknown

        var errorDescription: String? {
            switch self {
            case .noLocation(denied: true): "Location is off for Inglenook in the Settings app."
            case .noLocation(denied: false): "Inglenook couldn't tell where this device is."
            case .unknown: "Apple Maps couldn't say which town that is."
            }
        }
    }

    /// The area to search near, held in memory for 10 minutes and dropped on lock.
    func searchArea(now: Date = Date()) async throws -> SearchArea {
        let source = vault.webSearch.nearbyFrom
        if let known = searchAreaFound, known.source == source, now.timeIntervalSince(known.at) < 10 * 60 { return known.area }
        if isUITest, let area = SearchArea(town: "Sampleton", address: "Sampleton LS6 1AA") { return area }
        let mark = openMark
        let point: GeoPoint
        switch source {
        case .home:
            point = try await familyPoint(for: .webSearch, purpose: "Finding your area for a search")
        case .here:
            let here = await locationFinder.current()
            guard stillOpen(mark) else { throw CancellationError() }
            guard let here else { throw AreaProblem.noLocation(denied: locationFinder.denied) }
            point = here
        }
        guard stillOpen(mark) else { throw CancellationError() }
        let rough = WeatherRules.area(point)
        let line = beginSend(EgressRecord(host: ConnectorManifest.appleMapsDestination, purpose: "Finding which town to search near",
                                          sources: [.webSearch], bytesSent: 0))
        let area: SearchArea?
        do {
            guard let request = MKReverseGeocodingRequest(location: CLLocation(latitude: rough.latitude, longitude: rough.longitude))
            else { throw AreaProblem.unknown }
            let item = try await request.mapItems.first
            area = SearchArea(town: item?.addressRepresentations?.cityName, address: item?.address?.fullAddress)
            finishSend(line, .answered)
        } catch {
            finishSend(line, SendOutcome.of(error))
            throw AreaProblem.unknown
        }
        guard stillOpen(mark) else { throw CancellationError() }
        guard let area else { throw AreaProblem.unknown }
        searchAreaFound = (source, area, now)
        return area
    }

    /// The search with your area in it, when it asks for something nearby and Settings lets it say so.
    func withArea(_ search: CleanSearch, asked query: String) async throws -> CleanSearch {
        let level = vault.webSearch.nearby
        guard level != .nothing, SearchArea.isWanted(by: query) else { return search }
        return try await searchArea().put(in: search, level: level)
    }

    func setNearby(_ level: SearchAreaLevel? = nil, from source: SearchAreaSource? = nil) {
        update {
            if let level { $0.webSearch.nearby = level }
            if let source { $0.webSearch.nearbyFrom = source }
        }
        searchAreaFound = nil
    }
}
