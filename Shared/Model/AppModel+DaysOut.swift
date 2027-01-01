import Foundation
import InglenookCore

/// Days out that learn (Michael, 26 Dec 2026). Places and drive times come from Apple Maps, off until
/// switched on. The choosing is plain code on this device, from the family's own ratings, and no brain
/// is shown any of it.
extension AppModel {
    var daysOutOn: Bool { vault.policy.allows(.read, on: .daysOut) }

    enum PlaceProblem: LocalizedError {
        case noArea
        case notFound(String)

        var errorDescription: String? {
            switch self {
            case .noArea: "Inglenook doesn't know your area yet. Say where home is in Settings, People and invites."
            case .notFound(let area): "Apple Maps couldn't find \(area)."
            }
        }
    }

    /// Home if it is saved in Home and travel, or the home area in People, found once with Apple Maps
    /// and held in memory.
    func familyPoint(for source: ConnectorID, purpose: String) async throws -> GeoPoint {
        try await familyPoint(for: source, purpose: purpose, home: vault.travel.home?.point, area: vault.profiles.homeArea)
    }

    /// The same from what was gathered before, for a look that may go on once Inglenook has locked.
    func familyPoint(for source: ConnectorID, purpose: String, home: GeoPoint?, area words: String) async throws -> GeoPoint {
        if let home { return home }
        let area = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !area.isEmpty else { throw PlaceProblem.noArea }
        if let known = weatherAreaFound, known.name == area { return known.point }
        let line = beginSend(EgressRecord(host: ConnectorManifest.appleMapsDestination, purpose: purpose, sources: [source], bytesSent: 0))
        do {
            let point = try await travelTimes.point(for: area, near: nil)
            finishSend(line, .answered)
            if state == .unlocked { weatherAreaFound = (area, point) }
            return point
        } catch {
            finishSend(line, SendOutcome.of(error))
            throw PlaceProblem.notFound(area)
        }
    }

    /// What Apple Maps found for one tap: the ideas scored, and everywhere it named, for a wet day.
    struct DaysFound {
        var ideas: [OutingIdea] = []
        var places: [OutingPlace] = []
        var sites: [OutingPlace.ID: URL] = [:]
    }

    /// Ideas for exactly the people going, each with its journey. At most `DayOutPlanner.searches` searches, and
    /// `journeys` journeys less the ones kept for somewhere dry (`AppModel+DayOut.swift`). It reads nothing from the vault, so
    /// that it can go on once Inglenook has locked.
    /// - Parameter goesOn: looked at after each look-up. Once it is false nothing more is asked.
    func findDaysOut(_ inputs: DayOutInputs, while goesOn: () -> Bool) async throws -> DaysFound {
        let plan = inputs.plan, mode = inputs.mode
        // To about a kilometre, for the searches and for where each journey starts: never the house.
        let area = WeatherRules.area(try await familyPoint(for: .daysOut, purpose: "Finding your area for days out",
                                                                home: inputs.home, area: inputs.homeArea))
        guard goesOn() else { return DaysFound() }
        // A kind at a time, the likeliest for this group first.
        var found: [[FoundPlace]] = []
        var failure: Error?
        for kind in DayOutPlanner.kinds(for: plan, book: inputs.book, calendar: .current) {
            let line = beginSend(EgressRecord(host: ConnectorManifest.appleMapsDestination, purpose: "Looking for a day out",
                                              sources: [.daysOut], bytesSent: 0))
            do {
                found.append(try await OutingSearch.places(kind, near: area, metres: mode.searchMetres(plan.travel), isUITest: isUITest))
                finishSend(line, .answered)
            } catch {
                // None of a kind is an error to MapKit. The other kinds are still looked for.
                finishSend(line, SendOutcome.of(error))
                failure = error
            }
            guard goesOn() else { return DaysFound() }
        }
        // The first of each kind, then the second of each, so one kind doesn't take every journey.
        let longest = found.map(\.count).max() ?? 0
        let order = (0..<longest).flatMap { index in found.compactMap { $0.indices.contains(index) ? $0[index] : nil } }
        if order.isEmpty, let failure { throw failure }
        var driven: [(place: OutingPlace, driveMinutes: Int)] = []
        for place in order.map(\.place).prefix(DayOutPlanner.journeys - DayOutPlanner.show) {
            if let minutes = await journeyMinutes(from: area, to: place, by: mode, arriving: plan.start) { driven.append((place, minutes)) }
            guard goesOn() else { return DaysFound() }
        }
        return DaysFound(ideas: OutingScorer.ideas(driven, plan: plan, book: inputs.book, calendar: .current), places: order.map(\.place),
                         sites: Dictionary(order.compactMap { one in one.site.map { (one.place.id, $0) } }, uniquingKeysWith: { first, _ in first }))
    }

    /// How long one journey takes, from Apple Maps, with its line in the Sent log. Nil when it has no answer.
    func journeyMinutes(from start: GeoPoint, to place: OutingPlace, by mode: TravelMode, arriving: Date) async -> Int? {
        guard let destination = JourneyDestination(name: place.name, point: place.point) else { return nil }
        let line = beginSend(EgressRecord(host: ConnectorManifest.appleMapsDestination, purpose: "How long the journey takes",
                                          sources: [.daysOut], bytesSent: 0))
        do {
            let seconds = try await travelTimes.seconds(from: start, to: destination, by: mode, arriving: arriving)
            finishSend(line, .answered)
            return max(1, Int((seconds / 60).rounded(.up)))
        } catch {
            finishSend(line, SendOutcome.of(error))
            return nil
        }
    }

    /// The day out to ask "How was it?" about, on Today.
    func outingToAsk(now: Date = Date()) -> Outing? { vault.outings.toAsk(now: now, calendar: .current) }

    /// A like worth offering, while learning from days out isn't Off.
    var likeToOffer: (person: FamilyProfile, kind: OutingKind)? {
        guard vault.policy.learning.mode(for: .daysOut) != .off else { return nil }
        return vault.outings.likeToOffer(profiles: vault.profiles.people)
    }

    /// A dislike worth offering, on the same terms.
    var dislikeToOffer: (person: FamilyProfile, kind: OutingKind)? {
        guard vault.policy.learning.mode(for: .daysOut) != .off else { return nil }
        return vault.outings.dislikeToOffer(profiles: vault.profiles.people)
    }

    /// Adds a kind of place to what someone doesn't like, after their tap, with where it came from.
    func acceptDislike(_ kind: OutingKind, for person: FamilyProfile.ID) {
        var book = vault.profiles
        _ = try? book.addTag(kind.plural, to: .dislikes, for: person, source: .daysOut)
        update {
            $0.profiles = book
            $0.outings.declineDislike(kind, for: person)
        }
    }

    /// Adds a kind of place to someone's likes, after their tap, with where it came from.
    func acceptLike(_ kind: OutingKind, for person: FamilyProfile.ID) {
        var book = vault.profiles
        // A full list, or one already there, is left as it is, and it isn't offered again.
        _ = try? book.addTag(kind.plural, to: .likes, for: person, source: .daysOut)
        update {
            $0.profiles = book
            $0.outings.declineLike(kind, for: person)
        }
    }
}
