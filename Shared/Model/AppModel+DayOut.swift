import Foundation
import InglenookCore

// A whole day out (Michael, 30 Dec 2026): up to three, each with how to get there, parking, lunch, the weather,
// what to take and what it may cost. Everything comes from a tap or a question, and nothing runs by itself.
//
// What one tap may ask, at most, each with its line in the Sent log:
// - Apple Maps: 6 searches for a kind of place, one look round each of the 3 places shown, and 10 journeys.
// - Apple Weather, while Weather is on: the forecast for each of the 3 places, to about a kilometre.
// Prices are a web search of their own, on a tap for one place.

/// The days found, shared by the screen and the conversation. In memory only, and gone when Inglenook locks.
struct DayOutSession {
    /// A day that was chosen, for one Undo.
    struct Chosen {
        let id: String
        var outing: Outing.ID?
        var event: String?
        let at: Date
    }

    var size = DayOutSize.big
    var plan: OutingPlan?
    var days: [DayOut] = []
    var small: [SmallDay] = []
    /// Small ideas shown already, so "Something else" is something else.
    var seen: Set<String> = []
    var isLooking = false
    /// Apple Maps was asked, which the answer in the conversation says.
    var askedApple = false
    var problem: String?
    /// Looking up what a place costs, and why that stopped.
    var pricing: Set<DayOut.ID> = []
    var priceNotes: [DayOut.ID: String] = [:]
    /// The lines a picnic put on the shopping list.
    var picnics: [DayOut.ID: [UUID]] = [:]
    var chosen: Chosen?
    /// The turn in the conversation that last offered one, and which it offered.
    var turn: AppModel.Exchange.ID?
    var place = 0
    /// Goes up with each look, so an answer to an older one is dropped.
    var look = 0
    /// Asked for in a private chat, so it goes with it, and a price check on it leaves no words in the Sent log.
    var isPrivate = false
}

extension AppModel {
    /// Days out go by this unless the family has chosen another way for them.
    var dayOutMode: TravelMode { vault.outings.wishes.mode ?? vault.travel.usualMode }

    /// Finds up to three days for these people and this time, on a tap or a question. The best is whole when this
    /// returns, and the rest fill in after it.
    func planDaysOut(_ plan: OutingPlan) async {
        guard state == .unlocked, daysOutOn, !dayOuts.isLooking else { return }
        let mark = openMark, look = dayOuts.look + 1, mode = dayOutMode
        dayOuts = DayOutSession(plan: plan, isLooking: true, look: look)
        func isCurrent() -> Bool { stillOpen(mark) && dayOuts.look == look }
        let found: DaysFound
        do {
            found = try await findDaysOut(plan, by: mode)
        } catch {
            guard isCurrent() else { return }
            dayOuts.problem = error.localizedDescription
            if case PlaceProblem.noArea = error { dayOuts.askedApple = false } else { dayOuts.askedApple = true }
            dayOuts.isLooking = false
            return
        }
        guard isCurrent() else { return }
        dayOuts.askedApple = true
        let events = vault.policy.allows(.read, on: .calendar) ? self.events(from: plan.start, to: plan.end) : []
        dayOuts.days = DayOutPlanner.days(from: found.ideas, plan: plan, by: mode, wishes: vault.outings.wishes, events: events, sites: found.sites,
                                          calendar: .current)
        let ids = dayOuts.days.map(\.id)
        if let best = ids.first { await fill(best, from: found.places) }
        guard isCurrent() else { return }
        guard ids.count > 1 else {
            dayOuts.isLooking = false
            return
        }
        Task {
            for id in ids.dropFirst() where isCurrent() { await fill(id, from: found.places) }
            if isCurrent() { dayOuts.isLooking = false }
        }
    }

    private func dayOut(_ id: DayOut.ID) -> DayOut? { dayOuts.days.first { $0.id == id } }

    private func change(_ id: DayOut.ID, _ change: (inout DayOut) -> Void) {
        guard let index = dayOuts.days.firstIndex(where: { $0.id == id }) else { return }
        change(&dayOuts.days[index])
    }

    /// The car parks, lunch, weather and wet day for one place.
    private func fill(_ id: DayOut.ID, from places: [OutingPlace]) async {
        let mark = openMark, look = dayOuts.look
        func isCurrent() -> Bool { stillOpen(mark) && dayOuts.look == look && daysOutOn }
        guard let day = dayOut(id) else { return }
        let line = beginSend(EgressRecord(host: ConnectorManifest.appleMapsDestination, purpose: "Parking and lunch near a place", sources: [.daysOut], bytesSent: 0))
        var near: [NearPlace]?
        do {
            near = try await OutingSearch.near(day.place, isUITest: isUITest)
            finishSend(line, .answered)
        } catch {
            finishSend(line, SendOutcome.of(error))
        }
        guard isCurrent() else { return }
        // No answer is not "none close by", so nothing is said.
        if let near {
            change(id) {
                $0.parking = NearPlace.nearest(.parking, in: near)
                $0.food = NearPlace.nearest(.food, in: near)
            }
        }
        let weather = await dayOutWeather(at: day.place, on: day.times.arrive)
        guard isCurrent() else { return }
        change(id) { $0.weather = weather }
        guard let whole = dayOut(id), let dry = DayOutPlanner.wetDay(for: whole, among: places), let here = whole.place.point else { return }
        let journey = await journeyMinutes(from: here, to: dry, by: whole.mode, arriving: whole.times.arrive)
        guard isCurrent(), let minutes = journey, DayOutPlanner.isNearEnough(minutes) else { return }
        change(id) { $0.ifWet = DayOut.WetDay(place: dry, minutes: minutes) }
    }

    private func dayOutWeather(at place: OutingPlace, on day: Date) async -> DayOutWeather {
        guard weatherOn else { return .off }
        guard !DayOutWeather.isTooFar(day, now: Date(), calendar: .current) else { return .tooFar }
        guard let point = place.point, let found = try? await forecast(at: WeatherRules.area(point), purpose: "The weather for a day out"),
              let there = WeatherRules.day(day, in: found.days, calendar: .current) else { return .unknown }
        return .day(there)
    }

    /// What to take, with the family's own changes for that kind of place.
    func packList(for day: DayOut) -> [String] {
        PackRules.list(for: day.place.kind, going: day.going, weather: day.weather.day, on: day.times.leave, picnic: dayOuts.picnics[day.id] != nil,
                       own: vault.outings.pack(for: day.place.kind), calendar: .current)
    }

    /// Not this one: it goes, and why is remembered as before.
    func passOver(_ day: DayOut, because reason: OutingPass.Reason) {
        update {
            $0.outings.pass(OutingPass(place: day.place, reason: reason, day: MealDay.stamp(Date(), calendar: .current), driveMinutes: day.minutes))
        }
        dayOuts.days.removeAll { $0.id == day.id }
        dayOuts.place = min(dayOuts.place, max(dayOuts.days.count - 1, 0))
    }

    /// Things for a picnic, on the shopping list. Ones on it already are left as they are.
    func shopForPicnic(_ day: DayOut) -> String {
        guard dayOuts.picnics[day.id] == nil else { return "They're on the shopping list already." }
        let names = Picnic.shopping(for: day.going)
        var added: [UUID] = []
        setMeals { added = $0.list.add(names, reason: .added(by: nil), at: Date()).added }
        dayOuts.picnics[day.id] = added
        return added.isEmpty ? "Everything for a picnic is on the shopping list already."
            : "Added \(added.count) \(added.count == 1 ? "thing" : "things") for a picnic to the shopping list." + (day.going.contains { !$0.allergies.isEmpty } ? " Check the labels for allergies." : "")
    }

    // MARK: Prices

    /// "Check prices and opening times", for one place, on a tap. A web search like any other, with the place's name,
    /// the day and those words in it. The adding up is done here.
    func checkPrices(for id: DayOut.ID) async {
        guard state == .unlocked, daysOutOn, let day = dayOut(id), !dayOuts.pricing.contains(id) else { return }
        dayOuts.priceNotes[id] = nil
        if let problem = webSearchProblem { return dayOuts.priceNotes[id] = problem }
        let mark = openMark, look = dayOuts.look
        dayOuts.pricing.insert(id)
        let outcome = await searchForPrices(of: day)
        guard stillOpen(mark), dayOuts.look == look else { return }
        dayOuts.pricing.remove(id)
        switch outcome {
        case .success(let prices) where prices.isEmpty: dayOuts.priceNotes[id] = "No page gave a price or a time for it. Look at their website."
        case .success(let prices): change(id) { $0.cost = DayOutCost(prices, for: $0, on: $0.times.arrive, calendar: .current) }
        case .failure(let stopped): dayOuts.priceNotes[id] = stopped.why
        }
    }

    private struct PricesStopped: Error { let why: String }

    private func searchForPrices(of day: DayOut) async -> Result<DayOutPrices, PricesStopped> {
        func stopped(_ why: String) -> Result<DayOutPrices, PricesStopped> { .failure(PricesStopped(why: why)) }
        let ask = brain(for: .ask), kind = ask.kind, mark = openMark
        let name = WebSearch.searcher(kind) ?? kind.name, now = Date()
        // A day planned in a private chat: the Sent log lists the search without its words.
        let isPrivate = dayOuts.isPrivate
        let words = DayOutPrices.words(for: day.place.name, on: day.times.arrive, calendar: .current)
        // `ownWords` false: the name is Apple's words, so any amount in it comes out.
        let search: CleanSearch
        switch await WebSearchShield.clean(words, people: vault.webSearchPeople(query: words), places: vault.webSearchPlaces, ownWords: false,
                                           placeWords: vault.webSearchPlaceWords, model: isUITest ? nil : ShieldOnDevice.step) {
        case .ready(let ready): search = ready
        case .blocked(let block):
            // No on-device model in a UI test, and no network either: the invented answer below.
            guard isUITest, let cleaned = block.fallback else {
                return stopped("Nothing was sent: Inglenook couldn't be sure the place's name wasn't someone's. Look at their website instead.")
            }
            search = cleaned
        }
        // Something was taken out of the name, so the search would be about somewhere else.
        guard search.removed.isEmpty else { return stopped("Nothing was sent: part of the place's name reads as private. Look at their website instead.") }
        if isUITest {
            // No network in UI tests: invented prices.
            update { $0.record(EgressRecord(host: WebSearch.host(kind) ?? name, purpose: DayOutPrices.purpose, sources: [.webSearch], bytesSent: words.utf8.count,
                                            sentText: isPrivate ? nil : search.text, removed: search.removed)) }
            return .success(Self.inventedPrices(day.site, now: now))
        }
        var searches = 0
        defer { countSearches(searches) }
        do {
            try await agreeCost(ask, CostEstimate.search(upTo: vault.searchLimits.allowance(on: Date())))
            var whole: WebSearch.Reply?, paused: [[String: Any]]?
            for _ in 0...PriceCheck.maxContinuations {
                // A lock ends it, even if Inglenook has been unlocked again since.
                guard stillOpen(mark) else { return stopped("Inglenook locked, so nothing more was sent.") }
                // Built afresh each time from the settings as they are now, so switching web search or Days out off stops the next send.
                guard daysOutOn else { return stopped("Days out is off, so nothing more was sent.") }
                let request = try WebSearch.request(vault.webSearch, brain: ask, on: vault.webSearchOn, apiKey: vault.brainKey(for: kind), search: search,
                                                    searches: max(vault.searchLimits.allowance(on: Date()) - searches, 0), paused: paused,
                                                    instructions: DayOutPrices.instructions, maxTokens: DayOutPrices.tokens)
                let line = EgressRecord(host: request.url?.host ?? name, purpose: DayOutPrices.purpose, sources: [.webSearch],
                                        bytesSent: request.httpBody?.count ?? 0, sentText: isPrivate ? nil : search.text, removed: search.removed)
                let sent = try await logged(line) {
                    try await counted(request, networkGuard: vault.webSearchGuard(searchingWith: kind), for: .webSearch)
                }
                guard stillOpen(mark) else { return stopped("Inglenook locked before the answer came.") }
                let read = try WebSearch.reply(from: sent.data, kind: kind)
                searches += read.searches
                paused = read.paused
                whole = whole.map { $0.carriedOn(by: read) } ?? read
                if paused == nil { break }
            }
            guard let reply = whole else { return stopped("The search didn't finish.") }
            return .success(DayOutPrices.read(reply, seenAt: now))
        } catch let agreed as CostNotAgreed {
            return stopped(agreed.localizedDescription)
        } catch is WebSearch.Refusal {
            return stopped(webSearchProblem ?? "Nothing was sent.")
        } catch let refused as FamilyKeyStopped {
            return stopped(refused.localizedDescription)
        } catch BrainError.provider(let status, _) {
            return stopped(status == 401 || status == 403 ? "\(name) refused the key. Check it in Settings, Brain." : "\(name) answered with an error (\(status)).")
        } catch is NetworkGuardError {
            return stopped("Web search isn't switched on for \(name), so nothing was sent.")
        } catch {
            return stopped("The search didn't finish. Try again in a minute.")
        }
    }

    private static func inventedPrices(_ site: URL?, now: Date) -> DayOutPrices {
        var prices = DayOutPrices(seenAt: now)
        guard let page = site else { return prices }
        prices.adult = FoundPrice(pence: 1_250, page: page)
        prices.child = FoundPrice(pence: 800, page: page)
        prices.underThree = FoundPrice(pence: 0, page: page)
        prices.parking = FoundPrice(pence: 500, page: page)
        prices.childAges = 3...16
        prices.opening = .hours(from: "10:00", to: "17:00", page: page)
        prices.booking = page
        return prices
    }

    // MARK: Go with this one

    /// Keeps the day, with what to take, and on a tap puts it in the calendar with its place, when to leave and lunch.
    /// Nothing is ever booked.
    /// - Parameter inCalendar: only for a tap. A yes in words keeps it here and no more: the calendar is outside
    ///   Inglenook, and a place's name is someone else's words (rule 4).
    func goWith(_ day: DayOut, inCalendar: Bool) -> String {
        guard state == .unlocked else { return "Unlock Inglenook first." }
        let calendar = Calendar.current, pack = packList(for: day)
        // Chosen aloud first and then tapped, it is the same day out.
        let before = dayOuts.chosen.flatMap { $0.id == day.id ? $0 : nil }
        var outing = Outing(id: before?.outing ?? UUID(), place: day.place, day: MealDay.stamp(day.times.leave, calendar: calendar), who: day.going.map(\.id))
        outing.pack = pack.map { PackItem(name: $0) }
        let leave = calendar.dateComponents([.hour, .minute], from: day.times.leave)
        outing.leaveAt = (leave.hour ?? 0) * 60 + (leave.minute ?? 0)
        var chosen = DayOutSession.Chosen(id: day.id, outing: outing.id, event: before?.event, at: Date())
        let bag = calendar.isDateInToday(day.times.leave) ? "What to take is on Home." : "What to take is on Home the evening before."
        var said = "\(day.place.name) is planned. \(bag)"
        if inCalendar, canWriteCalendar, chosen.event == nil {
            let draft = EventDraft(title: day.place.name, start: day.times.arrive, end: day.times.goHome, location: day.place.name,
                                   notes: DayOutWords.notes(day, pack: pack, calendar: calendar))
            do {
                let made = try addDayOutEvent(draft, leave: day.times.leave)
                chosen.event = made.id
                said = "\(made.message). \(bag)"
            } catch {
                return error.localizedDescription
            }
        }
        update { $0.outings.set(outing) }
        dayOuts.chosen = chosen
        return said
    }

    /// The same for something small, which has no place to remember.
    func goWith(_ small: SmallDay) -> String {
        guard state == .unlocked, canWriteCalendar else { return DeviceSourceError.readOnly.localizedDescription }
        let draft = EventDraft(title: small.title, start: small.start, end: small.start.addingTimeInterval(Double(small.minutes) * 60),
                               notes: small.need.isEmpty ? nil : "Bring: \(small.need.joined(separator: ", ")).")
        do {
            let made = try addDayOutEvent(draft, leave: nil)
            dayOuts.chosen = DayOutSession.Chosen(id: small.id, outing: nil, event: made.id, at: Date())
            return made.message + "."
        } catch {
            return error.localizedDescription
        }
    }

    private func addDayOutEvent(_ draft: EventDraft, leave: Date?) throws -> (message: String, id: String) {
        // UI tests have no calendar to write to.
        if isUITest { return ("Added \(draft.cleanTitle) to Home", "") }
        var alerts: [Date] = []
        if let leave {
            alerts.append(leave.addingTimeInterval(-LeaveByPlanner.nudgeLead))
            // The evening before, when there is time to pack.
            let calendar = Calendar.current
            if let before = calendar.date(byAdding: .day, value: -1, to: leave), let evening = calendar.date(bySettingHour: 18, minute: 30, second: 0, of: before),
               evening > Date() { alerts.append(evening) }
        }
        let made = try sources.addDayOut(draft, alertsAt: alerts)
        Task { await refresh() }
        return made
    }

    /// Whether the last day chosen can still be taken back.
    var canUndoDayOut: Bool { dayOuts.chosen.map { Date().timeIntervalSince($0.at) <= Self.undoWindow } ?? false }

    /// One Undo for all of it: the event, the day kept here and anything a picnic put on the shopping list.
    func undoDayOut() async -> String {
        guard canUndoDayOut, let chosen = dayOuts.chosen else { return "This can no longer be undone here." }
        dayOuts.chosen = nil
        if let outing = chosen.outing { update { $0.outings.remove(outing) } }
        if let lines = dayOuts.picnics.removeValue(forKey: chosen.id) { setMeals { $0.list.removeUnticked(lines) } }
        guard let event = chosen.event, !event.isEmpty else { return "Undone." }
        do {
            try sources.removeEvent(id: event)
        } catch {
            return "It's off Home, but \(error.localizedDescription)"
        }
        await refresh()
        return "Undone."
    }

    /// The day out to pack for, on Home the evening before and that morning.
    func outingToPack(now: Date = Date()) -> Outing? {
        #if DEBUG
        if DayOutSeed.isTheEveningBefore { return vault.outings.outings.first { $0.pack?.isEmpty == false } }
        #endif
        return vault.outings.toPack(now: now, calendar: .current)
    }

    // MARK: Something small

    /// Ideas for home or close by, worked out here. Nothing is looked up.
    func findSomethingSmall(_ size: DayOutSize, going: [FamilyProfile], start: Date, end: Date) {
        let same = dayOuts.size == size && dayOuts.plan?.start == start ? dayOuts.seen : []
        var session = DayOutSession(size: size, look: dayOuts.look + 1)
        session.plan = OutingPlan(going: going, start: start, end: end)
        func ideas(_ skipping: Set<String>) -> [SmallDay] {
            SmallDay.ideas(size, for: going, start: start, end: end, weather: weather(on: start), skipping: skipping, calendar: .current)
        }
        session.small = ideas(same)
        // Round again once every one has been shown.
        if session.small.isEmpty { session.small = ideas([]) }
        session.seen = same.union(session.small.map(\.title))
        dayOuts = session
    }
}
