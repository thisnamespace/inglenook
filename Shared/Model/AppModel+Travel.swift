import Foundation
import InglenookCore

/// Directions and leave-by times (roadmap 2.11, steps 1 and 2). Directions hands the journey to
/// another app only when tapped, so it needs no source. Leave-by times need Travel times on, and
/// Calendars to read: Apple Maps works out each journey, and nothing is kept but in memory.
extension AppModel {
    var travelOn: Bool {
        vault.policy.grant(for: .travel).access >= .read && vault.policy.grant(for: .calendar).access >= .read
    }

    /// Leave-by times by event id, for the events with a place in the next day.
    var leaveByTimes: [String: Date] {
        guard travelOn else { return [:] }
        let now = Date(), modes = wayModes(now: now)
        return LeaveByPlanner.times(events: events, estimates: travelEstimates, mode: vault.travel.usualMode, modes: modes,
                                    sooner: modes.isEmpty ? [:] : waySooner(now: now), marginMinutes: vault.travel.marginMinutes, now: now)
    }

    func leaveBy(for event: FamilyEvent) -> Date? { leaveByTimes[event.id] }

    /// One choice per way of travelling, the usual one first. Empty for an event with no place.
    /// `handOff` is the chosen app; `fallback` is what opens if that app isn't installed. iOS 27
    /// retired asking which apps are installed, so on iPhone and iPad the chosen app's link is
    /// tried as a universal link first. The Mac has no Citymapper or Google Maps app, so it goes
    /// straight to the fallback.
    func directions(for event: FamilyEvent) -> [JourneyChoice] {
        guard let destination = JourneyDestination(event: event) else { return [] }
        let usual = way(for: event)?.mode ?? vault.travel.usualMode
        // For Citymapper, whose links take one. Nothing else about the event goes.
        let arriving = event.isAllDay ? nil : event.arrival()
        let modes = [usual] + TravelMode.allCases.filter { $0 != usual }
        let apps = vault.travel.apps
        return modes.compactMap { mode in
            guard let fallback = JourneyLink.handOff(to: destination, by: mode, apps: apps, installed: [], arriving: arriving) else { return nil }
            #if os(iOS)
            let chosen = JourneyLink.handOff(to: destination, by: mode, apps: apps, installed: Set(JourneyApp.allCases), arriving: arriving) ?? fallback
            #else
            let chosen = fallback
            #endif
            return JourneyChoice(mode: mode, handOff: chosen, fallback: fallback)
        }
    }

    // MARK: Home, work and travel

    func setTravelTimes(on: Bool) async {
        await setGrant(Grant(access: on ? .read : .off), for: .travel)
        if !on { forgetTravel() }
    }

    /// Looks the address up with Apple Maps and saves it as home, the starting point.
    func saveHome(address: String) async {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        travelProblem = nil
        let line = recordAppleMapsLookup(purpose: "Finding home")
        do {
            let point = try await travelTimes.point(for: trimmed, near: lastLocation)
            finishSend(line, .answered)
            // Locked while Apple Maps answered: there is no vault to save it in. Type it again.
            guard state == .unlocked else { return }
            update {
                $0.travel.home = SavedPlace(name: trimmed, point: point)
                $0.travel.start = .home
                // The town is in the address, so it isn't asked for too. One typed already stays.
                if $0.profiles.homeArea.isEmpty, let area = HomeArea.inAddress(trimmed) { $0.profiles.homeArea = area }
            }
            travelEstimates = [:]
            await syncTravelTimes()
        } catch {
            finishSend(line, SendOutcome.of(error))
            travelProblem = error.localizedDescription
        }
    }

    /// Saves where this device is now as home.
    func saveHomeHere() async {
        travelProblem = nil
        guard let here = await currentLocation() else {
            travelProblem = locationFinder.denied
                ? "Location is off for Inglenook in the Settings app."
                : "Inglenook couldn't tell where this device is. Try again outdoors, or type the address."
            return
        }
        guard state == .unlocked else { return }
        update {
            $0.travel.home = SavedPlace(name: "Where I was on " + Date().formatted(.dateTime.day().month(.wide)), point: here)
            $0.travel.start = .home
        }
        travelEstimates = [:]
        await syncTravelTimes()
    }

    func deleteHome() async {
        update {
            $0.travel.home = nil
            $0.travel.start = .currentLocation
        }
        travelEstimates = [:]
        await syncTravelTimes()
    }

    func updateTravel(_ change: (inout TravelSettings) -> Void) async {
        update { change(&$0.travel) }
        await syncTravelTimes()
    }

    /// Drops every travel time and the last known location, for lock and erase.
    func forgetTravel() {
        travelEstimates = [:]
        wayDesk.clear()
        lastLocation = nil
        travelProblem = nil
    }

    // MARK: Looking up

    private func currentLocation() async -> GeoPoint? {
        if isUITest { return GeoPoint(latitude: 51.5034, longitude: -0.1276) }
        let mark = openMark
        let here = await locationFinder.current()
        // Locked while it was found: where the device is doesn't stay in memory.
        guard stillOpen(mark) else { return nil }
        if let here { lastLocation = here }
        return here
    }

    /// Asks Apple Maps for the journeys still needed, then brings the briefing and nudges in line.
    /// Runs while unlocked, at each refresh and when Home, work and travel changes.
    func syncTravelTimes() async {
        guard state == .unlocked else { return }
        let before = leaveByTimes
        await lookUpTravelTimes()
        let mark = openMark
        let waysChanged = await lookAtWays()
        guard stillOpen(mark) else { return }
        if waysChanged || leaveByTimes != before { await syncBriefing() }
    }

    private func lookUpTravelTimes() async {
        guard travelOn else {
            travelEstimates = [:]
            return
        }
        let now = Date()
        let settings = vault.travel
        let wanted = events.filter { LeaveByPlanner.wantsTravelTime($0, now: now) }
        guard !wanted.isEmpty else { return }
        let mark = openMark
        let origin: GeoPoint?
        if settings.start == .home, let home = settings.home {
            origin = home.point
        } else {
            origin = await currentLocation()
        }
        guard let origin else {
            travelProblem = settings.start == .home
                ? "Save home in Travel, under your face on Home, or start from where you are."
                : locationFinder.denied ? "Location is off for Inglenook in the Settings app, so there are no leave-by times. Save home in Travel, under your face on Home, instead."
                : "Inglenook couldn't tell where this device is, so there are no leave-by times yet."
            return
        }
        travelProblem = nil
        let modes = wayModes(now: now)
        let due = LeaveByPlanner.lookups(events: wanted, estimates: travelEstimates, mode: settings.usualMode, modes: modes,
                                         from: origin, now: now)
        for event in due {
            guard let destination = JourneyDestination(event: event), stillOpen(mark), travelOn else { break }
            let mode = modes[event.id] ?? settings.usualMode
            // In the Sent log before Apple Maps is asked, so a lock while it answers can't leave it out.
            let line = recordAppleMapsLookup(purpose: "Travel time")
            do {
                let seconds = try await travelTimes.seconds(from: origin, to: destination, by: mode,
                                                            arriving: event.arrival())
                finishSend(line, .answered)
                // Locked while Apple Maps answered: no travel time stays in memory.
                guard stillOpen(mark) else { return }
                travelEstimates[event.id] = TravelEstimate(eventID: event.id, eventStart: event.start, mode: mode,
                                                           from: origin, seconds: seconds, lookedUp: Date())
            } catch {
                finishSend(line, SendOutcome.of(error))
                // No time for this one; the next refresh tries again.
                travelEstimates[event.id] = nil
            }
        }
        guard stillOpen(mark) else { return }
        // Times for events that have gone or lost their place are dropped.
        let keep = Set(wanted.map(\.id))
        travelEstimates = travelEstimates.filter { keep.contains($0.key) }
    }

    /// One line in the Sent log per lookup: Apple Maps and the time, with no places. Written as
    /// the lookup starts; its id is for `finishSend` once Apple Maps answers.
    private func recordAppleMapsLookup(purpose: String) -> UUID {
        beginSend(EgressRecord(host: ConnectorManifest.appleMapsDestination, purpose: purpose,
                               sources: [.travel], bytesSent: 0))
    }

    /// Leave-by nudges, at the briefing level, with the others in `syncNudges`, and those for a way with a problem,
    /// within the same share of iOS's 64.
    func leaveByNudges(level: BriefingLevel, now: Date) -> [Nudge] {
        let ways = wayNudges(level: level, now: now)
        guard vault.nudges.leaveBy, travelOn else { return ways }
        let leaving = LeaveByPlanner.nudges(events: eventsForOthers, times: leaveByTimes, level: level, now: now, calendar: .current)
        return Array((ways + leaving).prefix(LeaveByPlanner.maxNudges))
    }
}
