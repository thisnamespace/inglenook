import Foundation

// A day out that was being looked at and isn't chosen yet (Michael's decision, 1 Jan 2027). It is in the vault, so leaving
// half-way or a lock loses nothing, and what was looked up since joins it after Face ID. There is one, and it holds the
// places and no more: never the weather, which goes out of date, and never an event. The times are worked out again from
// the live calendar when it is opened.

public struct DayOutDraft: Codable, Sendable, Equatable, Identifiable {
    public static let lifetime: TimeInterval = 30 * 24 * 60 * 60

    /// A car park or somewhere to eat, as it was shown.
    struct Near: Codable, Sendable, Equatable {
        var name: String
        var point: GeoPoint
    }

    /// Somewhere indoors, close by.
    struct Wet: Codable, Sendable, Equatable {
        var place: OutingPlace
        var minutes: Int
    }

    /// One place to choose from.
    public struct Option: Codable, Sendable, Equatable {
        public let place: OutingPlace
        let site: URL?
        /// One way.
        let minutes: Int
        var reasons: [String]
        let beenBefore: Bool
        /// Nil until looked for.
        var parking: [Near]?
        var food: [Near]?
        var wet: Wet?
        /// What a web search found, before any adding up for the family.
        public internal(set) var prices: DayOutPrices?
        /// The lines a picnic put on the shopping list.
        var packing: [UUID]?
        /// The times last shown, only to say so when they have moved.
        let leave: Date
        let home: Date

        init(_ day: DayOut, packing: [UUID]?) {
            place = day.place
            site = day.site
            minutes = day.minutes
            reasons = day.reasons.filter { !OutingScorer.isAboutWeather($0) }
            beenBefore = day.beenBefore
            parking = day.parking?.map { Near(name: $0.name, point: $0.point) }
            food = day.food?.map { Near(name: $0.name, point: $0.point) }
            wet = day.ifWet.map { Wet(place: $0.place, minutes: $0.minutes) }
            prices = day.cost?.prices
            self.packing = packing
            leave = day.times.leave
            home = day.times.home
        }

        /// Names of places are someone else's words: each goes through its own type again, which makes it one line and cuts it.
        private func day(going: [FamilyProfile], mode: TravelMode, times: DayOutTimes, calendar: Calendar) -> DayOut {
            func near(_ found: [Near]?, _ sort: NearPlace.Sort) -> [NearPlace]? {
                found.map { $0.prefix(NearPlace.show).map { NearPlace(name: $0.name, sort: sort, point: $0.point, near: place) } }
            }
            func again(_ place: OutingPlace) -> OutingPlace { OutingPlace(name: place.name, kind: place.kind, point: place.point) }
            var day = DayOut(place: again(place), going: going, mode: mode, minutes: minutes, times: times, reasons: reasons, beenBefore: beenBefore, site: site)
            day.parking = near(parking, .parking)
            day.food = near(food, .food)
            day.ifWet = wet.map { DayOut.WetDay(place: again($0.place), minutes: $0.minutes) }
            day.cost = prices.map { DayOutCost($0, for: day, on: times.arrive, calendar: calendar) }
            return day
        }

        /// Nil when it no longer fits.
        func day(_ plan: OutingPlan, mode: TravelMode, wishes: DayOutWishes, events: [FamilyEvent], calendar: Calendar) -> DayOut? {
            guard let times = DayOutClock.times(for: place.kind, minutes: minutes, by: mode, plan: plan, wishes: wishes, events: events, calendar: calendar) else { return nil }
            return day(going: plan.going, mode: mode, times: times, calendar: calendar)
        }

        /// This one with what was looked up for it since.
        fileprivate mutating func take(_ found: Option) {
            parking = parking ?? found.parking
            food = food ?? found.food
            wet = wet ?? found.wet
            if let newer = found.prices, prices.map({ $0.seenAt < newer.seenAt }) ?? true { prices = newer }
        }
    }

    /// The same for everything found in one look, so what comes later joins what is here.
    public let id: UUID
    public let start: Date
    public let end: Date
    /// Who is going, as `FamilyProfile` ids.
    public private(set) var going: [UUID]
    public let mode: TravelMode
    let budget: Budget
    public private(set) var options: [Option]
    /// Which of them it had got to, as the conversation offers them one at a time.
    public let place: Int
    public let savedAt: Date

    /// Nil with nothing to choose from.
    /// - Parameter picnics: the lines each day's picnic put on the shopping list.
    public init?(id: UUID, plan: OutingPlan, mode: TravelMode, days: [DayOut], picnics: [DayOut.ID: [UUID]] = [:], place: Int = 0, savedAt: Date) {
        guard !days.isEmpty, !plan.going.isEmpty else { return nil }
        self.id = id
        start = plan.start
        end = plan.end
        going = plan.going.map(\.id)
        self.mode = mode
        budget = plan.budget
        options = days.prefix(DayOutPlanner.show).map { Option($0, packing: picnics[$0.id]) }
        self.place = place
        self.savedAt = savedAt
    }

    enum CodingKeys: String, CodingKey { case id, start, end, going, mode, budget, options, place, savedAt }

    /// A place this build can't read is dropped and the rest kept. With none left there is no draft.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        start = try c.decode(Date.self, forKey: .start)
        end = try c.decode(Date.self, forKey: .end)
        going = try c.decode([UUID].self, forKey: .going)
        mode = try c.decode(TravelMode.self, forKey: .mode)
        budget = ((try? c.decodeIfPresent(Budget.self, forKey: .budget)) ?? nil) ?? .any
        options = Array(try c.decode([Lenient<Option>].self, forKey: .options).compactMap(\.value).prefix(DayOutPlanner.show))
        place = ((try? c.decodeIfPresent(Int.self, forKey: .place)) ?? nil) ?? 0
        savedAt = try c.decode(Date.self, forKey: .savedAt)
        guard !options.isEmpty, !going.isEmpty, end > start else {
            throw DecodingError.dataCorruptedError(forKey: .options, in: c, debugDescription: "Nothing to choose from")
        }
    }

    /// "Saturday 16 January, 2 places to choose from".
    public func line(calendar: Calendar) -> String {
        "\(Bills.text(start, "EEEE d MMMM", calendar)), \(options.count) \(options.count == 1 ? "place" : "places") to choose from"
    }

    /// Its last day has gone, or it is 30 days old. A date well in the future, which only a wrong clock gives, counts as old.
    public func isOver(now: Date, calendar: Calendar) -> Bool {
        let age = now.timeIntervalSince(savedAt)
        return calendar.startOfDay(for: end) < calendar.startOfDay(for: now) || age >= Self.lifetime || age < -60 * 60
    }

    /// Without someone whose profile has gone, or nil with nobody left. Why each place was picked may name them, so that goes.
    public func without(_ person: UUID) -> DayOutDraft? {
        guard going.contains(person) else { return self }
        var draft = self
        draft.going.removeAll { $0 == person }
        for index in draft.options.indices { draft.options[index].reasons = [] }
        return draft.going.isEmpty ? nil : draft
    }

    /// Only one of its places, with the prices just found for it.
    public func only(_ place: OutingPlace.ID, with prices: DayOutPrices) -> DayOutDraft? {
        guard var option = options.first(where: { $0.place.id == place }) else { return nil }
        option.prices = prices
        var draft = self
        draft.options = [option]
        return draft
    }

    /// What was found while the person was away, with this. For the same look it joins this, place by place, and one passed
    /// over since doesn't come back. For another, the newer stays.
    func joined(by found: DayOutDraft) -> DayOutDraft {
        guard found.id == id else { return found.savedAt > savedAt ? found : self }
        var all = self
        for index in all.options.indices {
            if let more = found.options.first(where: { $0.place.id == all.options[index].place.id }) { all.options[index].take(more) }
        }
        return all
    }

    // MARK: Opening it again

    /// The days as they stand now.
    public struct Reopened: Sendable {
        public let plan: OutingPlan
        public let days: [DayOut]
        public let picnics: [DayOut.ID: [UUID]]
        /// Places that no longer fit the day.
        public let dropped: [String]
        /// One was dropped, or its times have changed.
        public let hasMoved: Bool

        /// What to say about it. Nil when it is as it was left.
        public var words: String? {
            guard hasMoved else { return nil }
            let changed = "Your calendar has changed, so the times are worked out again."
            guard !dropped.isEmpty else { return changed }
            return changed + " \(Recipients.list(dropped)) no longer \(dropped.count == 1 ? "fits" : "fit"), so \(dropped.count == 1 ? "it has" : "they have") gone."
        }
    }

    /// Worked out again from who is going, how they like to go and the calendar as they are now. Nil when nobody going is
    /// in the family any more.
    public func reopened(people: [FamilyProfile], travel: TravelLimit = .hour, wishes: DayOutWishes = DayOutWishes(), events: [FamilyEvent],
                         calendar: Calendar) -> Reopened? {
        let who = people.filter { going.contains($0.id) }
        guard !who.isEmpty else { return nil }
        let plan = OutingPlan(going: who, start: start, end: end, travel: travel, budget: budget)
        var days: [DayOut] = [], dropped: [String] = [], picnics: [DayOut.ID: [UUID]] = [:], hasMoved = false
        for option in options {
            guard let day = option.day(plan, mode: mode, wishes: wishes, events: events, calendar: calendar) else {
                dropped.append(option.place.name)
                continue
            }
            if day.times.leave != option.leave || day.times.home != option.home { hasMoved = true }
            picnics[day.id] = option.packing
            days.append(day)
        }
        return Reopened(plan: plan, days: days, picnics: picnics, dropped: dropped, hasMoved: hasMoved || !dropped.isEmpty)
    }
}

/// All that looking for a day out needs, gathered before its first look-up so that it can go on while Inglenook is locked
/// with nothing read from the vault. Of the calendar it has only when people are busy, and of each person nothing that
/// choosing a place doesn't use.
public struct DayOutInputs: Sendable {
    public let plan: OutingPlan
    public let mode: TravelMode
    public let wishes: DayOutWishes
    /// Where the family has been and what it passed over.
    public let book: OutingBook
    public let busy: [FamilyEvent]
    /// Home where it is saved, to about a kilometre, or the area in the family's own words.
    public let home: GeoPoint?
    public let homeArea: String

    /// - Parameter events: the calendar for that day, read live. Empty with Calendars off.
    public init(_ plan: OutingPlan, by mode: TravelMode, events: [FamilyEvent], from vault: Vault) {
        var plan = plan
        let names = plan.going.map(\.name)
        for index in plan.going.indices {
            plan.going[index].allergies = []
            plan.going[index].food = []
            plan.going[index].access = []
            plan.going[index].memberships = []
        }
        self.plan = plan
        self.mode = mode
        wishes = vault.outings.wishes
        book = vault.outings.forChoosing
        busy = events.filter { DayOutClock.counts($0, for: names) }.map {
            FamilyEvent(id: "", title: "", start: $0.start, end: $0.end, isAllDay: false, calendarID: "")
        }
        home = vault.travel.home.map { WeatherRules.area($0.point) }
        homeArea = vault.profiles.homeArea
    }
}

extension OutingBook {
    /// What choosing a place goes by, and nothing else.
    var forChoosing: OutingBook {
        var book = self
        book.draft = nil
        book.packs = []
        book.crafts = CraftBook()
        return book
    }

    /// The draft goes once its day has passed, or after 30 days.
    public mutating func tidyDraft(now: Date, calendar: Calendar) {
        if draft?.isOver(now: now, calendar: calendar) == true { draft = nil }
    }

    /// What was found while the person was away joins the draft, or is it when there is none.
    public mutating func take(_ found: DayOutDraft) { draft = draft?.joined(by: found) ?? found }
}

extension KeptAway {
    /// Days out found while the person was away: gone once one from the same look was chosen, its day has passed or nobody
    /// going is left. Anyone deleted comes out of it.
    mutating func followDaysOut(_ book: OutingBook, people: Set<FamilyProfile.ID>, now: Date, calendar: Calendar) {
        for result in results {
            guard case .dayOut(let found)? = result.finding else { continue }
            let left = found.going.filter { !people.contains($0) }.reduce(DayOutDraft?.some(found)) { $0?.without($1) }
            guard let left, !left.isOver(now: now, calendar: calendar), !book.outings.contains(where: { $0.id == found.id }) else {
                remove(result.id)
                continue
            }
            if left != found { leave(result.id, .dayOut(left), found: left.options.count) }
        }
    }

    /// Those nobody has opened, in the order they came.
    public func daysOut(besides going: AwayQueue = AwayQueue()) -> [(id: AwayResult.ID, draft: DayOutDraft)] {
        waiting(besides: going).compactMap { result in
            if case .dayOut(let draft)? = result.finding { (result.id, draft) } else { nil }
        }
    }
}
