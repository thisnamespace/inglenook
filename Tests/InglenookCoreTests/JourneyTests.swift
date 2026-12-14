import Foundation
import Testing
@testable import InglenookCore

// Invented places and times (AGENTS.md rule 7). Positions are public landmarks, not anyone's home.

@Suite("Journey hand-off")
struct JourneyLinkTests {
    private let trafalgar = GeoPoint(latitude: 51.50809, longitude: -0.12804)!
    private let leeds = GeoPoint(latitude: 53.79648, longitude: -1.54785)!

    private func query(_ url: URL?) -> [String: String] {
        let items = url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
        return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
    }

    @Test func greaterLondonHoldsItsOwnPlaces() {
        let inside: [(Double, Double)] = [(51.50809, -0.12804), (51.37236, -0.09940), (51.47002, -0.45429),
                                          (51.57510, 0.18320), (51.65200, -0.08000), (51.41200, -0.30000)]
        for (lat, lon) in inside {
            #expect(GreaterLondon.contains(GeoPoint(latitude: lat, longitude: lon)!), "\(lat), \(lon)")
        }
    }

    @Test func greaterLondonLeavesOutTownsBeyondIt() {
        let outside: [(Double, Double)] = [(51.65650, -0.39030), (51.23620, -0.57040), (51.75200, -1.25770),
                                           (50.82250, -0.13720), (53.79648, -1.54785), (51.76200, 0.46600)]
        for (lat, lon) in outside {
            #expect(!GreaterLondon.contains(GeoPoint(latitude: lat, longitude: lon)!), "\(lat), \(lon)")
        }
    }

    @Test func aPlaceWithNoPositionIsInLondonByNameOrPostcode() {
        #expect(GreaterLondon.mentioned(in: "Leisure Centre, London"))
        #expect(GreaterLondon.mentioned(in: "1 Example Road, SW1A 1AA"))
        #expect(GreaterLondon.mentioned(in: "e8 3pb"))
        #expect(!GreaterLondon.mentioned(in: "Londonderry Road, Leeds LS1 4AP"))
        #expect(!GreaterLondon.mentioned(in: "Room E1"))
        #expect(!GreaterLondon.mentioned(in: "Swimming pool"))
    }

    @Test func aPositionDecidesOverTheName() {
        let leedsWithLondonInName = JourneyDestination(name: "London Road", point: leeds)!
        #expect(!leedsWithLondonInName.isInLondon)
        #expect(JourneyDestination(name: "Square", point: trafalgar)!.isInLondon)
    }

    @Test func anEventWithNoPlaceHasNoDestination() {
        let event = FamilyEvent(id: "a", title: "Piano", start: Date(), end: Date(), calendarID: "c", location: "  \n ")
        #expect(JourneyDestination(event: event) == nil)
    }

    @Test func aPlaceOnSeveralLinesBecomesOne() {
        let event = FamilyEvent(id: "a", title: "Piano", start: Date(), end: Date(), calendarID: "c",
                                location: "Music School\n12 Sample Street\n")
        #expect(JourneyDestination(event: event)?.name == "Music School, 12 Sample Street")
    }

    @Test func theDefaultsAreMichaelsChoice() {
        let apps = JourneyApps.standard
        #expect(apps.app(for: .transitLondon) == .citymapper)
        #expect(apps.app(for: .transitElsewhere) == .googleMaps)
        #expect(apps.app(for: .driving) == .googleMaps)
        #expect(apps.app(for: .walking) == .appleMaps)
        #expect(apps.app(for: .cycling) == .appleMaps)
    }

    @Test func citymapperIsOfferedForPublicTransportOnly() {
        var apps = JourneyApps.standard
        apps.set(.citymapper, for: .driving)
        apps.set(.citymapper, for: .walking)
        #expect(apps.app(for: .driving) == .googleMaps)
        #expect(apps.app(for: .walking) == .appleMaps)
        apps.set(.citymapper, for: .transitElsewhere)
        #expect(apps.app(for: .transitElsewhere) == .citymapper)
        for route in [HandOffRoute.driving, .walking, .cycling] { #expect(!route.choices.contains(.citymapper)) }
    }

    @Test func choicesSurviveTheVaultAndUnknownOnesAreDropped() throws {
        var apps = JourneyApps.standard
        apps.set(.appleMaps, for: .driving)
        let data = try JSONEncoder().encode(apps)
        #expect(try JSONDecoder().decode(JourneyApps.self, from: data) == apps)
        let newer = Data(#"{"driving":"waze","hovercraft":"appleMaps","walking":"googleMaps"}"#.utf8)
        let read = try JSONDecoder().decode(JourneyApps.self, from: newer)
        #expect(read.app(for: .driving) == .googleMaps)
        #expect(read.app(for: .walking) == .googleMaps)
    }

    @Test func publicTransportInLondonOpensCitymapperWithOnlyThePlace() {
        let destination = JourneyDestination(name: "Gallery & Café", point: trafalgar)!
        let handOff = JourneyLink.handOff(to: destination, by: .transit, apps: .standard, installed: [.citymapper])
        #expect(handOff?.app == .citymapper)
        #expect(handOff?.website == false)
        #expect(handOff?.url.host == "citymapper.com")
        let items = query(handOff?.url)
        #expect(items == ["endcoord": "51.50809,-0.12804", "endname": "Gallery & Café"])
    }

    @Test func publicTransportElsewhereOpensGoogleMaps() {
        let destination = JourneyDestination(name: "Museum", point: leeds)!
        let handOff = JourneyLink.handOff(to: destination, by: .transit, apps: .standard, installed: [.googleMaps])
        #expect(handOff?.app == .googleMaps)
        #expect(query(handOff?.url) == ["api": "1", "destination": "53.79648,-1.54785", "travelmode": "transit"])
    }

    @Test func drivingAndCyclingUseEachAppsOwnWords() {
        let destination = JourneyDestination(name: "Park")!
        #expect(query(JourneyLink.url(for: .googleMaps, to: destination, by: .driving))["travelmode"] == "driving")
        #expect(query(JourneyLink.url(for: .googleMaps, to: destination, by: .cycling))["travelmode"] == "bicycling")
        #expect(query(JourneyLink.url(for: .appleMaps, to: destination, by: .cycling))["mode"] == "cycling")
        #expect(query(JourneyLink.url(for: .appleMaps, to: destination, by: .transit))["mode"] == "transit")
    }

    @Test func aPlaceWithNoPositionGoesByName() {
        let destination = JourneyDestination(name: "Pool + Gym, SE1 7PB")!
        let citymapper = JourneyLink.url(for: .citymapper, to: destination, by: .transit)
        #expect(query(citymapper) == ["endaddress": "Pool + Gym, SE1 7PB", "endname": "Pool + Gym, SE1 7PB"])
        #expect(citymapper?.absoluteString.contains("%2B") == true)
        #expect(query(JourneyLink.url(for: .appleMaps, to: destination, by: .walking))["destination"] == "Pool + Gym, SE1 7PB")
    }

    @Test func anAppThatIsNotInstalledOpensItsWebsite() {
        let destination = JourneyDestination(name: "Square", point: trafalgar)!
        let handOff = JourneyLink.handOff(to: destination, by: .transit, apps: .standard, installed: [])
        #expect(handOff?.app == .citymapper)
        #expect(handOff?.website == true)
        #expect(handOff?.label == "Citymapper website")
    }

    @Test func walkingFallsBackToAppleMaps() {
        var apps = JourneyApps.standard
        apps.set(.googleMaps, for: .walking)
        let destination = JourneyDestination(name: "Square", point: trafalgar)!
        #expect(JourneyLink.handOff(to: destination, by: .walking, apps: apps, installed: [.googleMaps])?.app == .googleMaps)
        let fallback = JourneyLink.handOff(to: destination, by: .walking, apps: apps, installed: [])
        #expect(fallback?.app == .appleMaps)
        #expect(fallback?.website == false)
        #expect(fallback?.url.host == "maps.apple.com")
    }

    @Test func aPointIsWrittenToFiveDecimals() {
        #expect(GeoPoint(latitude: -33.8, longitude: 151.000004)!.text == "-33.80000,151.00000")
        #expect(GeoPoint(latitude: 0.5, longitude: -0.000071)!.text == "0.50000,-0.00007")
        #expect(GeoPoint(latitude: 91, longitude: 0) == nil)
        #expect(GeoPoint(latitude: .nan, longitude: 0) == nil)
    }
}

@Suite("Leave-by times")
struct LeaveByTests {
    private let now = Date(timeIntervalSince1970: 1_797_000_000)
    private let home = GeoPoint(latitude: 51.4, longitude: -0.2)!
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func event(_ id: String, _ title: String = "Swimming", inHours hours: Double, place: String? = "Leisure Centre",
                       allDay: Bool = false) -> FamilyEvent {
        let start = now.addingTimeInterval(hours * 3600)
        return FamilyEvent(id: id, title: title, start: start, end: start.addingTimeInterval(3600), isAllDay: allDay,
                           calendarID: "cal", location: place, person: "Sam")
    }

    private func estimate(_ event: FamilyEvent, minutes: Double, mode: TravelMode = .driving, ago: TimeInterval = 0,
                          from: GeoPoint? = nil) -> TravelEstimate {
        TravelEstimate(eventID: event.id, eventStart: event.start, mode: mode, from: from ?? home,
                       seconds: minutes * 60, lookedUp: now.addingTimeInterval(-ago))
    }

    @Test func onlyTimedEventsWithAPlaceInTheNextDayWantATime() {
        #expect(LeaveByPlanner.wantsTravelTime(event("a", inHours: 2), now: now))
        #expect(!LeaveByPlanner.wantsTravelTime(event("b", inHours: 2, place: nil), now: now))
        #expect(!LeaveByPlanner.wantsTravelTime(event("c", inHours: 2, allDay: true), now: now))
        #expect(!LeaveByPlanner.wantsTravelTime(event("d", inHours: -1), now: now))
        #expect(!LeaveByPlanner.wantsTravelTime(event("e", inHours: 25), now: now))
    }

    @Test func leaveByTakesOffTheJourneyAndTheMargin() {
        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 17, minute: 0))!
        let leave = LeaveByPlanner.leaveBy(start: start, travel: 20 * 60 + 30, marginMinutes: 5)
        #expect(LeaveByPlanner.label(leave, calendar: calendar) == "Leave by 16:34")
    }

    @Test func theMarginStartsAtFiveMinutesAndStaysInRange() {
        #expect(TravelSettings.standard.marginMinutes == 5)
        #expect(TravelSettings(marginMinutes: 500).marginMinutes == 60)
        var settings = TravelSettings.standard
        settings.marginMinutes = -3
        #expect(settings.marginMinutes == 0)
    }

    @Test func lookupsAreSoonestFirstAndCapped() {
        let events = (0..<12).map { event("e\($0)", inHours: Double(12 - $0)) }
        let due = LeaveByPlanner.lookups(events: events, estimates: [:], mode: .driving, from: home, now: now)
        #expect(due.count == LeaveByPlanner.maxLookups)
        #expect(due.first?.id == "e11")
    }

    @Test func aFreshTimeIsNotLookedUpAgain() {
        let swim = event("a", inHours: 3)
        let fresh = [swim.id: estimate(swim, minutes: 20, ago: 60)]
        #expect(LeaveByPlanner.lookups(events: [swim], estimates: fresh, mode: .driving, from: home, now: now).isEmpty)
        let stale = [swim.id: estimate(swim, minutes: 20, ago: 3600)]
        #expect(LeaveByPlanner.lookups(events: [swim], estimates: stale, mode: .driving, from: home, now: now).count == 1)
        let otherMode = [swim.id: estimate(swim, minutes: 20, mode: .walking)]
        #expect(LeaveByPlanner.lookups(events: [swim], estimates: otherMode, mode: .driving, from: home, now: now).count == 1)
        let elsewhere = GeoPoint(latitude: 51.5, longitude: -0.2)!
        #expect(LeaveByPlanner.lookups(events: [swim], estimates: fresh, mode: .driving, from: elsewhere, now: now).count == 1)
    }

    @Test func aMovedEventLosesItsTimeUntilLookedUpAgain() {
        var swim = event("a", inHours: 3)
        let known = [swim.id: estimate(swim, minutes: 20)]
        #expect(LeaveByPlanner.times(events: [swim], estimates: known, mode: .driving, marginMinutes: 5, now: now).count == 1)
        swim.start = swim.start.addingTimeInterval(1800)
        #expect(LeaveByPlanner.times(events: [swim], estimates: known, mode: .driving, marginMinutes: 5, now: now).isEmpty)
        #expect(LeaveByPlanner.lookups(events: [swim], estimates: known, mode: .driving, from: home, now: now).count == 1)
    }

    @Test func homeIsTheStartOnlyWhenChosenAndSaved() {
        let here = GeoPoint(latitude: 51.45, longitude: -0.1)!
        var settings = TravelSettings.standard
        #expect(settings.origin(currentLocation: here) == here)
        settings.start = .home
        #expect(settings.origin(currentLocation: here) == here)
        settings.home = SavedPlace(name: "Home", point: home)
        #expect(settings.origin(currentLocation: here) == home)
        #expect(settings.origin(currentLocation: nil) == home)
        settings.start = .currentLocation
        #expect(settings.origin(currentLocation: nil) == nil)
    }

    @Test func travelSettingsSurviveTheVault() throws {
        var vault = Vault.fresh
        vault.travel.home = SavedPlace(name: "1 Sample Lane\nSomewhere", point: home)
        vault.travel.start = .home
        vault.travel.usualMode = .transit
        vault.travel.marginMinutes = 15
        vault.travel.apps.set(.appleMaps, for: .driving)
        let data = try JSONEncoder().encode(vault)
        let read = try JSONDecoder().decode(Vault.self, from: data)
        #expect(read.travel == vault.travel)
        #expect(read.travel.home?.name == "1 Sample Lane Somewhere")
    }

    @Test func anOlderVaultOpensWithTravelAtItsDefaults() throws {
        let older = Data(#"{"version":1}"#.utf8)
        let read = try JSONDecoder().decode(Vault.self, from: older)
        #expect(read.travel == .standard)
        #expect(read.travel.home == nil)
        #expect(read.nudges.leaveBy == false)
    }

    @Test func travelTimesIsANewSourceThatStartsOffAndShowsNoBrainAnything() {
        let manifest = ConnectorManifest.manifest(for: .travel)
        #expect(manifest.name == "Travel times")
        #expect(manifest.hosts.isEmpty)
        #expect(manifest.maxCloudVisibility == .none)
        #expect(manifest.ownKeyMaxCloudVisibility == .none)
        #expect(manifest.maxAccess == .read)
        #expect(Vault.fresh.policy.grant(for: .travel).access == .off)
        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite, cloudVisibility: .full), for: .travel)
        #expect(policy.grant(for: .travel).access == .read)
        #expect(policy.cloudVisibility(for: .travel, yourKey: true) == CloudVisibility.none)
    }

    @Test func theNudgeComesTenMinutesBeforeAndSaysNoTitleAtCountsOnly() {
        let swim = event("a", "Swimming", inHours: 3)
        let times = LeaveByPlanner.times(events: [swim], estimates: [swim.id: estimate(swim, minutes: 25)],
                                         mode: .driving, marginMinutes: 5, now: now)
        let leave = times[swim.id]!
        let counts = LeaveByPlanner.nudges(events: [swim], times: times, level: .summary, now: now, calendar: calendar)
        #expect(counts.count == 1)
        #expect(counts[0].fire == leave.addingTimeInterval(-600))
        #expect(counts[0].kind == .leaveBy)
        #expect(!counts[0].body.contains("Swimming"))
        #expect(!counts[0].body.contains("Leisure"))
        #expect(counts[0].body.hasPrefix("Leave by "))
        let details = LeaveByPlanner.nudges(events: [swim], times: times, level: .details, now: now, calendar: calendar)
        #expect(details[0].body.contains("Swimming"))
        #expect(!details[0].body.contains("Leisure"))
        #expect(LeaveByPlanner.nudges(events: [swim], times: times, level: .off, now: now, calendar: calendar).isEmpty)
    }

    @Test func aNudgeWhoseTimeHasPassedIsNotSent() {
        let soon = event("a", inHours: 0.4)
        let times = [soon.id: now.addingTimeInterval(-60)]
        #expect(LeaveByPlanner.nudges(events: [soon], times: times, level: .details, now: now, calendar: calendar).isEmpty)
    }

    @Test func theLockScreenCopyHoldsOnlyHashesAndTimes() throws {
        let swim = event("event-id-123", "Swimming", inHours: 3)
        let times = [swim.id: now.addingTimeInterval(7200)]
        let copy = try #require(LeaveByPlanner.lockScreenCopy(events: [swim], times: times, level: .summary))
        let settings = LockScreenSettings(level: .summary, leaveBy: copy)
        let json = String(decoding: try JSONEncoder().encode(settings), as: UTF8.self)
        #expect(!json.contains("event-id-123"))
        #expect(!json.contains("Swimming"))
        #expect(!json.contains("Leisure"))
        let read = try JSONDecoder().decode(LockScreenSettings.self, from: Data(json.utf8))
        #expect(LeaveByPlanner.times(fromLockScreen: read.leaveBy, events: [swim]) == times)
        #expect(LeaveByPlanner.lockScreenCopy(events: [swim], times: times, level: .off) == nil)
        #expect(LeaveByPlanner.lockScreenCopy(events: [swim], times: [:], level: .details) == nil)
    }

    @Test func theBriefingSaysWhenToLeaveAtEachLevel() {
        let day = calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 6))!
        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 17))!
        let swim = FamilyEvent(id: "a", title: "Swimming", start: start, end: start.addingTimeInterval(3600),
                               calendarID: "cal", location: "Leisure Centre", person: "Sam")
        let leave = calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 16, minute: 35))!
        let counts = BriefingBuilder.build(for: day, events: [swim], level: .summary, calendar: calendar, leaveBy: ["a": leave])
        #expect(counts?.lines.contains("Leave by 16:35") == true)
        #expect(counts?.body.contains("Swimming") == false)
        #expect(counts?.body.contains("Leisure") == false)
        let details = BriefingBuilder.build(for: day, events: [swim], level: .details, calendar: calendar, leaveBy: ["a": leave])
        #expect(details?.lines.first == "17:00 Swimming (Sam), leave by 16:35")
        #expect(details?.body.contains("Leisure") == false)
        let without = BriefingBuilder.build(for: day, events: [swim], level: .details, calendar: calendar)
        #expect(without?.lines.first == "17:00 Swimming (Sam)")
    }

    @Test func aLockScreenFileFromBeforeLeaveByStillLoads() throws {
        let older = Data(#"{"level":"summary","hour":7,"minute":0,"personTags":{}}"#.utf8)
        let read = try JSONDecoder().decode(LockScreenSettings.self, from: older)
        #expect(read.leaveBy == nil)
    }

    @Test func anEventsPositionIsNeverWritten() throws {
        var swim = event("a", inHours: 3)
        swim.place = home
        let json = String(decoding: try JSONEncoder().encode(swim), as: UTF8.self)
        #expect(!json.contains("51.4"))
        #expect(!json.contains("place"))
    }
}
