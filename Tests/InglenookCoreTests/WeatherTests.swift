import Foundation
import Testing
@testable import InglenookCore

@Suite("Weather")
struct WeatherTests {
    @Test func itStartsOffAndNoBrainSeesIt() {
        let manifest = ConnectorManifest.manifest(for: .weather)
        #expect(manifest.hosts.isEmpty && manifest.maxAccess == .read)
        #expect(Vault.fresh.policy.grant(for: .weather).access == .off)
        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite, cloudVisibility: .full), for: .weather)
        #expect(policy.grant(for: .weather).access == .read)
        #expect(policy.cloudVisibility(for: .weather, yourKey: true) == CloudVisibility.none)
    }

    @Test func aLookUpIsForTheAreaAndNotTheHouse() throws {
        let area = WeatherRules.area(try #require(GeoPoint(latitude: 53.812_345, longitude: -1.576_543)))
        #expect(area == GeoPoint(latitude: 53.81, longitude: -1.58))
    }

    @Test func rainIsSaidOnlyWhenItIsLikely() {
        let wet = WeatherDay(date: Date(), symbol: "cloud.rain", words: "Rain", high: 8.4, low: 2.6, rainChance: 0.7)
        #expect(wet.short == "8°, 70% rain")
        #expect(wet.spoken == "Rain, 8° and 3° at night, 70% chance of rain")
        #expect(WeatherDay(date: Date(), symbol: "sun.max", words: "Clear", high: 19.6, low: 9, rainChance: 0.1).short == "20°")
    }

    @Test func itIsAskedForOnceAnHour() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(WeatherRules.isDue(last: nil, now: now))
        #expect(!WeatherRules.isDue(last: now.addingTimeInterval(-600), now: now))
        #expect(WeatherRules.isDue(last: now.addingTimeInterval(-3_600), now: now))
        // A clock put back doesn't stop it for good.
        #expect(WeatherRules.isDue(last: now.addingTimeInterval(600), now: now))
    }
}
