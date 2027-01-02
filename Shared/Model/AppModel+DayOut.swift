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
    /// The look that is filling these in.
    var look: DayOutLook?
    /// The look these came from, and the draft of them in the vault (`DayOutDraft`).
    var draftID = UUID()
    /// What to say about a draft just opened again: that its times have moved, or a place no longer fits.
    var pickedUp: String?
    /// The price checks under way, each as the thing that goes on.
    var priceJobs: [DayOut.ID: AwayResult.ID] = [:]
    /// Asked for in a private chat, so it goes with it, and a price check on it leaves no words in the Sent log.
    var isPrivate = false
}

/// One look for days out, and how far it has got. It has all it needs from the start (`DayOutInputs`), so it can go on once
/// Inglenook has locked and the session has gone.
@MainActor
final class DayOutLook {
    let inputs: DayOutInputs
    /// The draft's id too, and the id of its row on Home.
    let id: UUID
    let mark: LockWatch.Mark
    let isPrivate: Bool
    let startedAt = Date()
    var days: [DayOut] = []
    /// Everywhere that was found, for a wet day.
    var places: [OutingPlace] = []
    /// Apple Maps may be asked. Not for a draft with all of it there already.
    var looksUp = true
    var failure: Error?
    fileprivate var whenBestIsWhole: CheckedContinuation<Void, Never>?

    init(_ inputs: DayOutInputs, id: UUID, mark: LockWatch.Mark, isPrivate: Bool) {
        self.inputs = inputs
        self.id = id
        self.mark = mark
        self.isPrivate = isPrivate
    }

    fileprivate func bestIsWhole() {
        whenBestIsWhole?.resume()
        whenBestIsWhole = nil
    }
}

extension AppModel {
    /// Days out go by this unless the family has chosen another way for them.
    var dayOutMode: TravelMode { vault.outings.wishes.mode ?? vault.travel.usualMode }

    /// Finds up to three days for these people and this time, on a tap or a question. The best is whole when this
    /// returns, and the rest fill in after it. It goes on if the person leaves (Michael's decision, 1 Jan 2027).
    /// - Parameter isPrivate: asked for in a private chat: none of it is kept, and it stops at a lock.
    func planDaysOut(_ plan: OutingPlan, isPrivate: Bool = false) async {
        guard state == .unlocked, daysOutOn, !dayOuts.isLooking else { return }
        var session = DayOutSession(plan: plan, isLooking: true)
        session.isPrivate = isPrivate
        let look = DayOutLook(DayOutInputs(plan, by: dayOutMode, events: dayOutEvents(plan), from: vault), id: session.draftID, mark: openMark, isPrivate: isPrivate)
        session.look = look
        dayOuts = session
        await withCheckedContinuation { whole in
            look.whenBestIsWhole = whole
            Task {
                await run(look)
                look.bestIsWhole()
            }
        }
    }

    /// What is in the calendar for a day, read live. Empty with Calendars off.
    private func dayOutEvents(_ plan: OutingPlan) -> [FamilyEvent] {
        vault.policy.allows(.read, on: .calendar) ? events(from: plan.start, to: plan.end) : []
    }

    /// It is what the screen and the conversation are showing.
    private func isShown(_ look: DayOutLook) -> Bool { stillOpen(look.mark) && dayOuts.draftID == look.id }

    /// Whether it may ask for anything more: shown, or locked since and carried.
    private func goesOn(_ look: DayOutLook) -> Bool {
        if stillOpen(look.mark) { return isShown(look) && daysOutOn }
        guard !look.isPrivate, !Task.isCancelled else { return false }
        return state == .unlocked ? daysOutOn : awayWork.carries(look.id)
    }

    /// Looks, as something that goes on when there is anything to look up and it isn't private.
    private func run(_ look: DayOutLook) async {
        let job = AwayResult(id: look.id, kind: .dayOut, name: "A day out", startedAt: look.startedAt, sources: [.daysOut], again: .screen)
        do {
            if look.isPrivate || !look.looksUp {
                _ = try await findAndFill(look)
            } else {
                _ = try await keepGoing(job, steps: DayOutPlanner.show + 1, { [weak self] step -> DayOutDraft? in
                    guard let self else { throw LockedMeanwhile() }
                    self.awayWork.mayAsk(look.id, AwayAsking(host: ConnectorManifest.appleMapsDestination, purpose: "Looking for a day out", source: .daysOut))
                    return try await self.findAndFill(look, step: step)
                }, found: { draft in
                    job.ended(draft.map { AwayFinding.dayOut($0) }, found: draft?.options.count ?? 0)
                })
            }
        } catch {
            look.failure = look.failure ?? error
        }
        guard isShown(look) else { return }
        if let failure = look.failure, look.days.isEmpty {
            dayOuts.problem = failure.localizedDescription
            if case PlaceProblem.noArea = failure { dayOuts.askedApple = false } else { dayOuts.askedApple = true }
        }
        dayOuts.isLooking = false
    }

    /// The places, then what is round each. Stopped part-way, it gives what it has. Nil when there is nothing to choose from.
    private func findAndFill(_ look: DayOutLook, step: @MainActor (Int) -> Void = { _ in }) async throws -> DayOutDraft? {
        let inputs = look.inputs
        if look.days.isEmpty {
            let found: DaysFound
            do {
                guard goesOn(look) else { throw LockedMeanwhile() }
                found = try await findDaysOut(inputs, while: { goesOn(look) })
                guard goesOn(look) else { throw LockedMeanwhile() }
            } catch {
                // Kept for the screen: one that left the app and came back is still showing it.
                look.failure = error
                throw error
            }
            look.places = found.places
            func days(_ plan: OutingPlan, _ wishes: DayOutWishes, _ events: [FamilyEvent]) -> [DayOut] {
                DayOutPlanner.days(from: found.ideas, plan: plan, by: inputs.mode, wishes: wishes, events: events, sites: found.sites, calendar: .current)
            }
            if isShown(look), let plan = dayOuts.plan {
                dayOuts.askedApple = true
                look.days = days(plan, vault.outings.wishes, dayOutEvents(plan))
                dayOuts.days = look.days
                keepDayOutDraft()
            } else {
                look.days = days(inputs.plan, inputs.wishes, inputs.busy)
            }
        }
        step(1)
        for (done, id) in look.days.map(\.id).enumerated() where goesOn(look) {
            await fill(id, for: look)
            if isShown(look) { keepDayOutDraft() }
            if done == 0 { look.bestIsWhole() }
            step(done + 2)
        }
        return DayOutDraft(id: look.id, plan: inputs.plan, mode: inputs.mode, days: look.days, savedAt: look.startedAt)
    }

    private func dayOut(_ id: DayOut.ID) -> DayOut? { dayOuts.days.first { $0.id == id } }

    private func change(_ id: DayOut.ID, _ change: (inout DayOut) -> Void) {
        guard let index = dayOuts.days.firstIndex(where: { $0.id == id }) else { return }
        change(&dayOuts.days[index])
    }

    /// The same for a look, and for the screen while it is showing it.
    private func change(_ id: DayOut.ID, in look: DayOutLook, _ alter: (inout DayOut) -> Void) {
        if let index = look.days.firstIndex(where: { $0.id == id }) { alter(&look.days[index]) }
        if isShown(look) { change(id, alter) }
    }

    /// The car parks, lunch, weather and wet day for one place. What a draft had already isn't looked up again.
    private func fill(_ id: DayOut.ID, for look: DayOutLook) async {
        func current() -> DayOut? { look.days.first { $0.id == id } }
        guard let day = current() else { return }
        if look.looksUp, day.parking == nil {
            let line = beginSend(EgressRecord(host: ConnectorManifest.appleMapsDestination, purpose: "Parking and lunch near a place", sources: [.daysOut], bytesSent: 0))
            var near: [NearPlace]?
            do {
                near = try await OutingSearch.near(day.place, isUITest: isUITest)
                finishSend(line, .answered)
            } catch {
                finishSend(line, SendOutcome.of(error))
            }
            // No answer is not "none close by", so nothing is said.
            if let near {
                change(id, in: look) {
                    $0.parking = NearPlace.nearest(.parking, in: near)
                    $0.food = NearPlace.nearest(.food, in: near)
                }
            }
            guard goesOn(look) else { return }
        }
        // The forecast is never kept, so it is asked for only while somebody is here to see it.
        if isShown(look) {
            let weather = await dayOutWeather(at: day.place, on: day.times.arrive)
            guard goesOn(look) else { return }
            change(id, in: look) { $0.weather = weather }
        }
        guard look.looksUp, let whole = current(), whole.ifWet == nil, let dry = DayOutPlanner.wetDay(for: whole, among: look.places), let here = whole.place.point else { return }
        let journey = await journeyMinutes(from: here, to: dry, by: whole.mode, arriving: whole.times.arrive)
        guard goesOn(look), let minutes = journey, DayOutPlanner.isNearEnough(minutes) else { return }
        change(id, in: look) { $0.ifWet = DayOut.WetDay(place: dry, minutes: minutes) }
    }

    // MARK: Picking it up again

    /// What is being looked at goes into the vault, in place of an earlier one once there is something to choose from. Not
    /// one from a private chat, nor one chosen already.
    func keepDayOutDraft() {
        let found = dayOuts
        guard state == .unlocked, !found.isPrivate, found.chosen == nil, found.size == .big, let plan = found.plan, let mode = found.look?.inputs.mode else { return }
        if let draft = DayOutDraft(id: found.draftID, plan: plan, mode: mode, days: found.days, picnics: found.picnics, place: found.place, savedAt: Date()) {
            update { $0.outings.draft = draft }
        } else if vault.outings.draft?.id == found.draftID {
            // Every one was passed over.
            update { $0.outings.draft = nil }
        }
    }

    /// At an unlock: one whose day has passed, or that is a month old, goes.
    func tidyDayOutDraft() {
        guard vault.outings.draft != nil else { return }
        update { $0.outings.tidyDraft(now: Date(), calendar: .current) }
    }

    /// The day out left half-way, with what was found for it since. Nil when there is none, or it is on the screen already.
    var dayOutToPickUp: DayOutDraft? {
        guard daysOutOn else { return nil }
        var book = vault.outings
        for found in vault.away.daysOut(besides: awayWork.queue) { book.take(found.draft) }
        book.tidyDraft(now: Date(), calendar: .current)
        guard let draft = book.draft, draft.id != dayOuts.draftID || dayOuts.days.isEmpty else { return nil }
        return draft
    }

    /// Carry on: the draft opens with its times worked out again from the calendar as it is now, and anything not yet
    /// looked up for it is, from this tap. False when there is nothing left of it.
    @discardableResult
    func carryOnDayOut() -> Bool {
        guard state == .unlocked else { return false }
        let found = vault.away.daysOut(besides: awayWork.queue)
        if !found.isEmpty || vault.outings.draft != nil {
            update { vault in
                for one in found {
                    vault.outings.take(one.draft)
                    vault.away.remove(one.id)
                }
                vault.outings.tidyDraft(now: Date(), calendar: .current)
            }
        }
        guard let draft = vault.outings.draft else { return false }
        let calendarOn = vault.policy.allows(.read, on: .calendar)
        guard let open = draft.reopened(people: vault.profiles.people, travel: vault.profiles.travel, wishes: vault.outings.wishes,
                                        events: calendarOn ? events(from: draft.start, to: draft.end) : [], calendar: .current) else {
            update { $0.outings.draft = nil }
            return false
        }
        // What is still going on from before a lock brings the rest itself.
        let isMissing = daysOutOn && open.days.contains { $0.parking == nil } && !awayWork.queue.jobs.contains { $0.kind == .dayOut }
        let look = DayOutLook(DayOutInputs(open.plan, by: draft.mode, events: [], from: vault), id: draft.id, mark: openMark, isPrivate: false)
        look.days = open.days
        look.looksUp = isMissing
        var session = DayOutSession(plan: open.plan, days: open.days, isLooking: isMissing)
        session.draftID = draft.id
        session.look = look
        session.picnics = open.picnics
        session.place = open.days.indices.contains(draft.place) ? draft.place : 0
        session.pickedUp = open.words
        dayOuts = session
        keepDayOutDraft()
        if !open.days.isEmpty { Task { await run(look) } }
        return true
    }

    /// Delete, on the card or in What Inglenook knows: the draft, and anything found or still being looked up for it.
    func deleteDayOutDraft() {
        guard let id = dayOutToPickUp?.id ?? vault.outings.draft?.id else { return }
        awayWork.drop(id)
        if dayOuts.draftID == id {
            for job in dayOuts.priceJobs.values { awayWork.drop(job) }
            dayOuts = DayOutSession()
        }
        update { vault in
            vault.outings.draft = nil
            for one in vault.away.daysOut() { vault.away.remove(one.id) }
        }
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
        if let job = dayOuts.priceJobs[day.id] { awayWork.drop(job) }
        update {
            $0.outings.pass(OutingPass(place: day.place, reason: reason, day: MealDay.stamp(Date(), calendar: .current), driveMinutes: day.minutes))
        }
        dayOuts.days.removeAll { $0.id == day.id }
        dayOuts.look?.days.removeAll { $0.id == day.id }
        dayOuts.place = min(dayOuts.place, max(dayOuts.days.count - 1, 0))
        keepDayOutDraft()
    }

    /// Things for a picnic, on the shopping list. Ones on it already are left as they are.
    func shopForPicnic(_ day: DayOut) -> String {
        guard dayOuts.picnics[day.id] == nil else { return "They're on the shopping list already." }
        let names = Picnic.shopping(for: day.going)
        var added: [UUID] = []
        setMeals { added = $0.list.add(names, reason: .added(by: nil), at: Date()).added }
        dayOuts.picnics[day.id] = added
        keepDayOutDraft()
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
        let mark = openMark, draft = dayOuts.draftID
        dayOuts.pricing.insert(id)
        let outcome = await searchForPrices(of: day)
        guard stillOpen(mark), dayOuts.draftID == draft else { return }
        dayOuts.pricing.remove(id)
        dayOuts.priceJobs[id] = nil
        // They left, and what was found is on Home.
        guard let outcome else { return }
        switch outcome {
        case .success(let prices) where prices.isEmpty: dayOuts.priceNotes[id] = "No page gave a price or a time for it. Look at their website."
        case .success(let prices): change(id) { $0.cost = DayOutCost(prices, for: $0, on: $0.times.arrive, calendar: .current) }
        case .failure(let stopped): dayOuts.priceNotes[id] = stopped.why
        }
        keepDayOutDraft()
    }

    private struct PricesStopped: Error { let why: String }

    /// Nil when they left before the answer came, and it is on Home.
    private func searchForPrices(of day: DayOut) async -> Result<DayOutPrices, PricesStopped>? {
        func stopped(_ why: String) -> Result<DayOutPrices, PricesStopped> { .failure(PricesStopped(why: why)) }
        let ask = brain(for: .ask), kind = ask.kind
        let name = WebSearch.searcher(kind) ?? kind.name, now = Date()
        // A day planned in a private chat: the Sent log lists the search without its words, and it stops at a lock.
        let isPrivate = dayOuts.isPrivate, draftID = dayOuts.draftID
        let words = DayOutPrices.words(for: day.place.name, on: day.times.arrive, calendar: .current)
        // `ownWords` false: the name is Apple's words, so any amount in it comes out. It is a place the person tapped, so
        // where Apple's check can't finish, Inglenook's own takes its place (rule 8).
        let search: CleanSearch
        switch await WebSearchShield.clean(words, people: vault.webSearchPeople(query: words), places: vault.webSearchPlaces, ownWords: false,
                                           placeWords: vault.webSearchPlaceWords, standsIn: true, model: isUITest ? nil : ShieldOnDevice.step) {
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
        // Cleaned, and locked or another day out while it was.
        guard state == .unlocked, dayOuts.draftID == draftID else { return stopped("Nothing was sent.") }
        do {
            let guess = CostEstimate.search(upTo: vault.searchLimits.allowance(on: Date()))
            try await agreeCost(ask, guess)
            guard !isPrivate, let plan = dayOuts.plan, let mode = dayOuts.look?.inputs.mode,
                  let draft = DayOutDraft(id: draftID, plan: plan, mode: mode, days: dayOuts.days, picnics: dayOuts.picnics, savedAt: now) else {
                return .success(try await askForPrices(search, asking: ask, at: now, isPrivate: isPrivate))
            }
            // If they leave, what it found is on Home as this one place, without naming it.
            let job = AwayResult(kind: .dayOut, name: "Prices for a day out", sources: [.daysOut, .webSearch])
            dayOuts.priceJobs[day.id] = job.id
            let found = try await keepGoing(job, asking: kind, { [weak self] _ -> DayOutPrices in
                guard let self, self.state == .unlocked else { throw LockedMeanwhile() }
                self.awayWork.maySpend(job.id, AwaySpending(ask, for: .webSearch, guess: guess, countsSearches: true))
                return try await self.askForPrices(search, asking: ask, at: now, isPrivate: false, goesOn: job.id)
            }, found: { prices in
                let one = prices.isEmpty ? nil : draft.only(day.id, with: prices)
                return job.ended(one.map { AwayFinding.dayOut($0) }, found: one == nil ? 0 : 1)
            })
            return found.map { .success($0) }
        } catch let why as PricesStopped {
            return .failure(why)
        } catch is LockedMeanwhile {
            return stopped("Inglenook locked before the answer came.")
        } catch let agreed as CostNotAgreed {
            return stopped(agreed.localizedDescription)
        } catch is WebSearch.Refusal {
            return stopped(webSearchProblem ?? "Nothing was sent.")
        } catch let refused as FamilyKeyStopped {
            return stopped(refused.localizedDescription)
        } catch BrainError.provider(let status, _) {
            return stopped(status == 401 || status == 403 ? "\(name) refused the key. Check it in Settings, AI." : "\(name) answered with an error (\(status)).")
        } catch BrainError.declined {
            return stopped(BrainRouting.reason(BrainError.declined, brain: ask))
        } catch is NetworkGuardError {
            return stopped("Web search isn't switched on for \(name), so nothing was sent.")
        } catch {
            return stopped("The search didn't finish. Try again in a minute.")
        }
    }

    /// Asks, and carries on a search that paused. After a lock an answer already on its way is read, and nothing more goes.
    private func askForPrices(_ search: CleanSearch, asking ask: BrainSettings, at now: Date, isPrivate: Bool, goesOn away: AwayResult.ID? = nil) async throws -> DayOutPrices {
        let kind = ask.kind, name = WebSearch.searcher(kind) ?? kind.name, mark = openMark
        var searches = 0
        defer { countSearches(searches) }
        var whole: WebSearch.Reply?, paused: [[String: Any]]?
        for _ in 0...PriceCheck.maxContinuations {
            guard state == .unlocked else { throw LockedMeanwhile() }
            // Built afresh each time from the settings as they are now, so switching web search or Days out off stops the next send.
            guard daysOutOn else { throw PricesStopped(why: "Days out is off, so nothing more was sent.") }
            let request = try WebSearch.request(vault.webSearch, brain: ask, on: vault.webSearchOn, apiKey: vault.brainKey(for: kind), search: search,
                                                searches: max(vault.searchLimits.allowance(on: Date()) - searches, 0), paused: paused,
                                                instructions: DayOutPrices.instructions, maxTokens: DayOutPrices.tokens)
            let line = EgressRecord(host: request.url?.host ?? name, purpose: DayOutPrices.purpose, sources: [.webSearch],
                                    bytesSent: request.httpBody?.count ?? 0, sentText: isPrivate ? nil : search.text, removed: search.removed)
            let networkGuard = vault.webSearchGuard(searchingWith: kind)
            let sent = try await logged(line) { try await counted(request, networkGuard: networkGuard, for: .webSearch) }
            guard stillOpen(mark) || awayWork.carries(away) || (away != nil && state == .unlocked) else { throw LockedMeanwhile() }
            let read = try WebSearch.reply(from: sent.data, kind: kind)
            searches += read.searches
            paused = read.paused
            whole = whole.map { $0.carriedOn(by: read) } ?? read
            // Nothing is sent after a lock, even once Inglenook has been unlocked again.
            if paused == nil || !stillOpen(mark) { break }
        }
        guard let reply = whole else { throw PricesStopped(why: "The search didn't finish.") }
        return DayOutPrices.read(reply, seenAt: now)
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
        // Under the look's own id, so that whatever is still being looked up for it is known to be over.
        let isFirst = !vault.outings.outings.contains { $0.id == dayOuts.draftID }
        var outing = Outing(id: before?.outing ?? (isFirst ? dayOuts.draftID : UUID()), place: day.place, day: MealDay.stamp(day.times.leave, calendar: calendar), who: day.going.map(\.id))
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
        update {
            $0.outings.set(outing)
            if $0.outings.draft?.id == dayOuts.draftID { $0.outings.draft = nil }
        }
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
        // Back to choosing.
        keepDayOutDraft()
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
        var session = DayOutSession(size: size)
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
