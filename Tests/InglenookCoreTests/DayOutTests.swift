import Foundation
import Testing
@testable import InglenookCore

/// A whole day out. An invented family, invented places and invented prices.
@Suite("A whole day out")
struct DayOutTests {
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// Saturday 15 May 2027.
    static func at(_ hour: Int, _ minute: Int = 0, day: Int = 15) -> Date {
        utc.date(from: DateComponents(year: 2027, month: 5, day: day, hour: hour, minute: minute))!
    }

    static let robin = FamilyProfile(name: "Robin", birthYear: 1990, memberships: [ProfileTag(text: "Sample Trust")])
    static let ella = FamilyProfile(name: "Ella", stage: .child, birthMonth: 2, birthYear: 2019, likes: [ProfileTag(text: "castles")])
    static let juno: FamilyProfile = {
        var juno = FamilyProfile(name: "Juno", stage: .child, birthMonth: 3, birthYear: 2025, allergies: [ProfileTag(text: "milk")])
        juno.nap = NapTime(start: 13 * 60, minutes: 60)
        juno.bedtime = 18 * 60 + 30
        return juno
    }()
    static let here = GeoPoint(latitude: 52.0, longitude: -1.0)!
    static let castle = OutingPlace(name: "Thornby Castle", kind: .castle, point: here)
    static let wood = OutingPlace(name: "Bracken Wood", kind: .woodland, point: here)
    static let museum = OutingPlace(name: "Sample Museum", kind: .museum, point: GeoPoint(latitude: 52.02, longitude: -1.0)!)

    static func plan(_ going: [FamilyProfile], from: Int = 10, to: Int = 16) -> OutingPlan { OutingPlan(going: going, start: at(from), end: at(to)) }

    static func times(_ kind: OutingKind = .castle, _ going: [FamilyProfile] = [ella], minutes: Int = 28, by mode: TravelMode = .driving, from: Int = 10, to: Int = 16,
                      wishes: DayOutWishes = DayOutWishes(), events: [FamilyEvent] = []) -> DayOutTimes? {
        DayOutClock.times(for: kind, minutes: minutes, by: mode, plan: plan(going, from: from, to: to), wishes: wishes, events: events, calendar: utc)
    }

    static func event(_ title: String, _ from: Date, _ to: Date, person: String?) -> FamilyEvent {
        FamilyEvent(id: title, title: title, start: from, end: to, isAllDay: false, calendarID: "c", calendarTitle: "Home", person: person)
    }

    static func day(_ place: OutingPlace = castle, _ going: [FamilyProfile] = [robin, ella], mode: TravelMode = .driving, weather: DayOutWeather = .off) throws -> DayOut {
        let found = try #require(times(place.kind, going, by: mode))
        return DayOut(place: place, going: going, mode: mode, minutes: 28, times: found, reasons: ["Ella likes castles"], beenBefore: false, weather: weather)
    }

    static func weather(high: Double = 17, rain: Double = 0.1) -> DayOutWeather {
        .day(WeatherDay(date: at(0), symbol: "sun.max", words: "Sunny", high: high, low: 8, rainChance: rain))
    }

    // MARK: The order of the day

    @Test func theDayHasAnOrder() throws {
        let times = try #require(Self.times())
        #expect(times.leave == Self.at(10) && times.arrive == Self.at(10, 30))
        #expect(times.lunch == Self.at(12, 30))
        #expect(times.home <= Self.at(16) && times.home.timeIntervalSince(times.goHome) == 30 * 60)
        #expect(times.minutesThere >= OutingKind.castle.visitMinutes)
        #expect(DayOutWords.order(times, calendar: Self.utc).hasPrefix("Leave at 10:00, arrive 10:30. Lunch at 12:30. Home by "))
    }

    /// A nap while you are out falls in the car where it can, and never quietly in the middle.
    @Test func itGoesRoundANap() throws {
        let car = try #require(Self.times(.castle, [Self.juno], minutes: 60))
        let nap = DateInterval(start: Self.at(13), end: Self.at(14))
        let there = DateInterval(start: car.arrive, end: car.goHome)
        #expect((there.intersection(with: nap)?.duration ?? 0) == 0)
        #expect(car.notes.contains { $0.contains("Juno's nap falls in the car") })
        // With no car, a nap in the way is said.
        let bus = try #require(Self.times(.zoo, [Self.juno], minutes: 30, by: .transit, to: 17))
        #expect(bus.notes.contains { $0.hasPrefix("Juno's nap at 13:00 falls while you're there") })
    }

    @Test func itIsHomeBeforeBedAndTea() throws {
        let bed = try #require(Self.times(.beach, [Self.juno], from: 12, to: 20))
        #expect(bed.home <= Self.at(17, 30))
        #expect(bed.notes.contains("Home well before Juno's bedtime"))
        let tea = try #require(Self.times(wishes: DayOutWishes(teaAt: 15 * 60)))
        #expect(tea.home <= Self.at(15))
        #expect(tea.notes.contains("Home in time for tea"))
    }

    @Test func itGoesRoundTheCalendar() throws {
        let football = Self.event("Football", Self.at(9), Self.at(11), person: "Ella")
        let after = try #require(Self.times(events: [football]))
        #expect(after.leave >= Self.at(11, 15))
        #expect(after.notes.first == "After Football")
        // Somebody who isn't going takes no time.
        let others = Self.event("Haircut", Self.at(9), Self.at(15), person: "Sam")
        #expect(Self.times(events: [others])?.leave == Self.at(10))
        // One with nobody's name on it is everyone's.
        let grans = Self.event("Tea at Gran's", Self.at(14), Self.at(16), person: nil)
        let early = try #require(Self.times(events: [grans]))
        #expect(early.home <= Self.at(13, 45))
        // And where nothing fits, there is no day out.
        #expect(Self.times(events: [Self.event("Match", Self.at(11), Self.at(15), person: "Ella")]) == nil)
        #expect(Self.times(.zoo, minutes: 90) == nil)
    }

    @Test func lunchIsBeforeAfterOrThere() throws {
        let late = try #require(Self.times(from: 14, to: 18)), early = try #require(Self.times(.park, minutes: 5, from: 9, to: 12))
        let noon = try #require(Self.times(wishes: DayOutWishes(lunchAt: 12 * 60)))
        #expect(late.lunch == nil && late.lunchNote == "Have lunch before you leave")
        #expect(early.lunch == nil && early.lunchNote == "Lunch once you're home")
        #expect(noon.lunch == Self.at(12))
    }

    // MARK: Three at most

    @Test func atMostThreeAndNotAllAlike() {
        func idea(_ name: String, _ kind: OutingKind, _ score: Double, been: Bool = false) -> OutingIdea {
            OutingIdea(place: OutingPlace(name: name, kind: kind), driveMinutes: 20, score: score, reasons: [], checks: [], beenBefore: been)
        }
        let ideas = [idea("One", .castle, 9), idea("Two", .castle, 8), idea("Three", .castle, 7), idea("Four", .farm, 6), idea("Five", .museum, 5)]
        let days = DayOutPlanner.days(from: ideas, plan: Self.plan([Self.ella]), by: .driving, calendar: Self.utc)
        #expect(days.map(\.place.name) == ["One", "Four", "Five"])
        // Somewhere new is always there when there is one.
        let been = [idea("One", .castle, 9, been: true), idea("Two", .farm, 8, been: true), idea("Three", .museum, 7, been: true), idea("Four", .castle, 6)]
        #expect(DayOutPlanner.days(from: been, plan: Self.plan([Self.ella]), by: .driving, calendar: Self.utc).last?.place.name == "Four")
    }

    @Test func theLookUpsStayWithinTheirLimits() {
        let kinds = DayOutPlanner.kinds(for: Self.plan([Self.ella]), book: .empty, calendar: Self.utc)
        #expect(kinds.count <= DayOutPlanner.searches)
        #expect(kinds.contains { !$0.outdoors })
        #expect(DayOutPlanner.searches == 6 && DayOutPlanner.looksRound == 3 && DayOutPlanner.journeys == 10)
        #expect(TravelMode.walking.searchMetres(.twoHours) == 3_000 && TravelMode.driving.searchMetres(.hour) == TravelLimit.hour.searchMetres)
    }

    // MARK: Parking, lunch and the weather

    @Test func parkingIsNearestFirstWithItsOwnBeforeThat() throws {
        func near(_ name: String, _ sort: NearPlace.Sort, north: Double) -> NearPlace {
            NearPlace(name: name, sort: sort, point: GeoPoint(latitude: 52 + north, longitude: -1)!, near: Self.castle)
        }
        let found = [near("Station Road", .parking, north: 0.004), near("Mill Field", .parking, north: 0.001), near("Thornby Castle car park", .parking, north: 0.003),
                     near("Far Field", .parking, north: 0.05), near("The Corner Cafe", .food, north: 0.002)]
        let parking = NearPlace.nearest(.parking, in: found)
        #expect(parking.map(\.name) == ["Thornby Castle car park", "Mill Field", "Station Road"])
        #expect(parking[1].walkMinutes == 2)
        var day = try Self.day()
        #expect(DayOutWords.parking(day) == nil)
        day.parking = parking
        day.food = NearPlace.nearest(.food, in: found)
        let words = try #require(DayOutWords.parking(day))
        #expect(words.hasPrefix("Its own car park, about ") && words.hasSuffix("Check the charge."))
        #expect(!words.lowercased().contains("free") && !words.lowercased().contains("spaces"))
        #expect(DayOutWords.food(day).first?.hasPrefix("The Corner Cafe, about ") == true)
        day.parking = []
        #expect(DayOutWords.parking(day) == "Apple Maps shows no car park close by. Look before you go.")
        // By train there is nothing to park.
        var train = try Self.day(mode: .transit)
        train.parking = parking
        #expect(DayOutWords.parking(train) == nil)
    }

    @Test func aPicnicWaitsForTheWeatherAndAllergiesAreNeverCleared() throws {
        var dry = try Self.day(Self.wood, [Self.robin, Self.juno], weather: Self.weather())
        dry.food = []
        #expect(dry.suitsAPicnic == (dry.times.lunch != nil))
        let wet = try Self.day(Self.wood, weather: Self.weather(rain: 0.7)), unknown = try Self.day(Self.wood)
        #expect(!wet.suitsAPicnic && !unknown.suitsAPicnic)
        #expect(DayOutWords.food(dry).last == "Allergies going: milk. Inglenook can't check a menu, so ask before anyone eats.")
        // The basket leaves out what an allergy plainly rules out.
        #expect(Picnic.shopping(for: [Self.ella]).contains("Cheese"))
        #expect(!Picnic.shopping(for: [Self.juno]).contains("Cheese"))
    }

    @Test func aWetDayHasSomewhereToGo() throws {
        let day = try Self.day(Self.wood, weather: Self.weather(rain: 0.6))
        #expect(DayOutPlanner.wetDay(for: day, among: [Self.castle, Self.museum, Self.wood]) == Self.castle)
        let dry = try Self.day(Self.wood, weather: Self.weather()), indoors = try Self.day(Self.castle, weather: Self.weather(rain: 0.6))
        #expect(DayOutPlanner.wetDay(for: dry, among: [Self.museum]) == nil && DayOutPlanner.wetDay(for: indoors, among: [Self.museum]) == nil)
        var wet = day
        wet.ifWet = DayOut.WetDay(place: Self.museum, minutes: 10)
        #expect(DayOutWords.wetDay(wet) == "If it rains: Sample Museum, 10 minutes away.")
    }

    @Test func tooFarAheadSaysSo() throws {
        #expect(DayOutWeather.isTooFar(Self.at(10, day: 25), now: Self.at(9), calendar: Self.utc))
        #expect(!DayOutWeather.isTooFar(Self.at(10, day: 24), now: Self.at(9), calendar: Self.utc))
        let far = try Self.day(weather: .tooFar), off = try Self.day(), sunny = try Self.day(weather: Self.weather())
        #expect(DayOutWords.weather(far) == "It's too far ahead for a forecast.")
        #expect(DayOutWords.weather(off) == nil)
        #expect(DayOutWords.weather(sunny) == "Sunny, 17°.")
    }

    // MARK: What to take

    @Test func whatToTakeGoesByThePlaceTheWeatherAndTheAges() {
        func list(_ kind: OutingKind, _ going: [FamilyProfile], _ weather: DayOutWeather = .off, own: OutingPack? = nil) -> [String] {
            PackRules.list(for: kind, going: going, weather: weather.day, on: Self.at(10), own: own, calendar: Self.utc)
        }
        #expect(list(.farm, [Self.juno], Self.weather(rain: 0.8)).contains("Wellies"))
        #expect(list(.farm, [Self.juno]).contains("Nappies and wipes"))
        #expect(!list(.farm, [Self.ella]).contains { $0.hasPrefix("Nappies") })
        #expect(list(.beach, [Self.ella], Self.weather(high: 22)).contains("Sun cream and hats"))
        #expect(!list(.beach, [Self.ella], Self.weather(high: 12)).contains("Sun cream and hats"))
        #expect(list(.swimming, [Self.juno]).contains("Swimming things"))
        #expect(list(.castle, [Self.robin]) == ["Membership cards", "Water"])
        #expect(OutingKind.allCases.allSatisfy { list($0, [Self.robin, Self.juno], Self.weather(high: 5, rain: 0.9)).count <= PackRules.mostSuggested })
    }

    @Test func theFamilysOwnListIsKeptForTheKindOfPlace() throws {
        var book = OutingBook.empty
        book.take("  Binoculars ", to: .woodland)
        book.take("binoculars", to: .woodland)
        book.leave("Wellies", from: .woodland)
        let list = PackRules.list(for: .woodland, going: [Self.ella], weather: Self.weather(rain: 0.9).day, on: Self.at(10), own: book.pack(for: .woodland), calendar: Self.utc)
        #expect(list.last == "Binoculars" && list.filter { $0.lowercased() == "binoculars" }.count == 1)
        #expect(!list.contains("Wellies") && book.pack(for: .beach) == nil)
        // Put back on, it is Inglenook's again, and there is nothing left to keep.
        book.take("Wellies", to: .woodland)
        book.leave("Binoculars", from: .woodland)
        #expect(book.pack(for: .woodland) == nil && book == .empty)
    }

    @Test func theBagIsForTheEveningBefore() throws {
        var book = OutingBook.empty
        var outing = Outing(place: Self.castle, day: "2027-05-15", who: [Self.ella.id])
        outing.pack = [PackItem(name: "Water"), PackItem(name: "Towels")]
        outing.leaveAt = 585
        book.set(outing)
        #expect(book.toPack(now: Self.at(12, day: 14), calendar: Self.utc) == nil)
        #expect(book.toPack(now: Self.at(17, day: 14), calendar: Self.utc)?.id == outing.id)
        #expect(book.toPack(now: Self.at(8), calendar: Self.utc)?.id == outing.id)
        #expect(book.toPack(now: Self.at(13), calendar: Self.utc) == nil)
        book.pack("Water", true, for: outing.id)
        #expect(book.outings[0].pack?.first?.isIn == true && book.outings[0].pack?.last?.isIn == false)
        // It all comes back.
        #expect(try JSONDecoder().decode(OutingBook.self, from: JSONEncoder().encode(book)) == book)
    }

    // MARK: The cost

    static let page = "https://www.thornby.example/visit"

    static func reply(_ lines: [String], cited: String = "Adults £12.50, children £8.00, under 3s free. Parking £5. Family ticket £30.") -> WebSearch.Reply {
        WebSearch.Reply(text: lines.joined(separator: "\n"), citations: [.init(url: page, citedText: cited)], pages: [page: nil], searches: 1, paused: nil)
    }

    static let prices = ["ADULT|£12.50|\(page)", "CHILD|£8.00|\(page)", "UNDER3|free|\(page)", "PARKING|£5|\(page)", "OPEN|10:00|17:00|\(page)", "BOOK|\(page)"]

    @Test func theSearchIsThePlaceTheDayAndThoseWords() async throws {
        let words = DayOutPrices.words(for: "Thornby Castle", on: Self.at(10), calendar: Self.utc)
        #expect(words == "Thornby Castle prices and opening times on Saturday 15 May")
        let sam = ShieldPerson(names: ["Sam"], description: "a child")
        let outcome = await WebSearchShield.clean(words, people: [sam], now: Self.at(9), calendar: Self.utc) { _ in ShieldModelResult(found: []) }
        #expect(outcome == .ready(CleanSearch(text: words, removed: [], byModel: true)))
        #expect(DayOutPrices.purpose.hasPrefix(WebSearch.purpose))
    }

    @Test func theAddingUpIsDoneHere() throws {
        let found = DayOutPrices.read(Self.reply(Self.prices), seenAt: Self.at(9))
        #expect(found.adult?.pence == 1_250 && found.child?.pence == 800 && found.underThree?.pence == 0 && found.parking?.pence == 500)
        var day = try Self.day(Self.castle, [Self.robin, FamilyProfile(name: "Sam"), Self.ella, Self.juno])
        day.site = URL(string: "https://thornby.example")
        let cost = DayOutCost(found, for: day, on: Self.at(10), calendar: Self.utc)
        #expect(cost.ticketsPence == 3_300 && cost.totalPence == 3_800 && cost.band == .middling)
        #expect(cost.who == "two adults, one child and one little one" && cost.isOwnSite)
        let lines = cost.lines(under: 3_000, now: Self.at(20), calendar: Self.utc)
        #expect(lines.first == "About £33 for two adults, one child and one little one, plus £5 parking. Middling.")
        #expect(lines.contains("That's over the £30 you set."))
        #expect(lines.contains("Counting 3 to 15 as a child."))
        #expect(lines.contains("Open 10:00 to 17:00 that day."))
        #expect(lines.last == "From its own site, thornby.example, seen today.")
        #expect(cost.source(now: Self.at(20, day: 17), calendar: Self.utc) == "From its own site, thornby.example, seen 2 days ago.")
    }

    @Test func aFamilyTicketCountsWhenItIsLess() throws {
        let found = DayOutPrices.read(Self.reply(Self.prices + ["FAMILY|£30|2|2|\(Self.page)"]), seenAt: Self.at(9))
        let day = try Self.day(Self.castle, [Self.robin, FamilyProfile(name: "Sam"), Self.ella])
        #expect(DayOutCost(found, for: day, on: Self.at(10), calendar: Self.utc).ticketsPence == 3_000)
    }

    /// A price the page doesn't say, a page the search never found, and a price missing for someone going.
    @Test func nothingIsMadeUp() throws {
        let invented = DayOutPrices.read(Self.reply(["ADULT|£9.99|\(Self.page)", "CHILD|£8.00|https://elsewhere.example/visit", "UNDER3|free|\(Self.page)"], cited: "Adults £12.50"),
                                         seenAt: Self.at(9))
        #expect(invented.isEmpty)
        let some = DayOutPrices.read(Self.reply(["ADULT|£12.50|\(Self.page)"]), seenAt: Self.at(9))
        let day = try Self.day(), free = try Self.day(Self.wood)
        let cost = DayOutCost(some, for: day, on: Self.at(10), calendar: Self.utc)
        #expect(cost.totalPence == nil && cost.band == nil)
        #expect(cost.lines(now: Self.at(10), calendar: Self.utc).first == "An adult is £12.50. No price was found for everyone going, so it isn't added up.")
        // From another site, and not said to be its own.
        #expect(cost.source(now: Self.at(10), calendar: Self.utc) == "From thornby.example, seen today.")
        #expect(DayOutWords.costUnknown(day) == "Inglenook doesn't know what it costs.")
        #expect(DayOutWords.costUnknown(free) == "Usually free to go in. Check the parking charge.")
    }

    @Test func aMembershipCoversOnlyWhoHasIt() throws {
        var day = try Self.day()
        #expect(DayOutWords.membership(day) == nil)
        day.site = URL(string: "https://www.sampletrust.example/thornby")
        #expect(DayOutWords.membership(day) == "Robin usually goes free with Sample Trust membership.")
        let cost = DayOutCost(DayOutPrices.read(Self.reply(Self.prices), seenAt: Self.at(9)), for: day, on: Self.at(10), calendar: Self.utc)
        #expect(cost.ticketsPence == 800 && cost.who == "one child")
        let alone = DayOut(place: day.place, going: [Self.robin], mode: .driving, minutes: 28, times: day.times, reasons: [], beenBefore: false, site: day.site)
        #expect(DayOutWords.costUnknown(alone) == "Usually free with your Sample Trust membership.")
    }

    @Test func aLimitIsAnAmount() {
        #expect(DayOutWishes.pence(typed: "£40") == 4_000 && DayOutWishes.pence(typed: "12.50") == 1_250)
        #expect(DayOutWishes.pence(typed: "") == nil && DayOutWishes.pence(typed: "0") == nil && DayOutWishes.pence(typed: "lots") == nil)
    }

    // MARK: Said and answered

    @Test func theQuestionSaysHowBig() throws {
        func read(_ text: String) -> DayOutQuestion? { DayOutQuestion.read(text, people: [Self.ella], now: Self.at(9, day: 12), calendar: Self.utc) }
        let big = try #require(read("What shall we do on Saturday?"))
        #expect(big.size == nil && big.isBig(calendar: Self.utc) && big.time.start == Self.at(10))
        let home = try #require(read("What can we do at home on Saturday?"))
        #expect(home.size == .home && !home.isBig(calendar: Self.utc) && home.time.start == Self.at(10))
        #expect(read("What can we do at home?")?.size == .home)
        #expect(read("Something small to do today")?.size == .nearby)
        #expect(read("What could we do nearby with Ella tomorrow?")?.time.who == [Self.ella.id])
        let evening = try #require(read("What shall we do on Saturday evening?"))
        #expect(!evening.isBig(calendar: Self.utc))
        #expect(read("What can we do?") == nil && read("What can we do about the boiler?") == nil)
    }

    @Test func theReplyIsReadWhole() {
        #expect(DayOutReply.read("Plan that one, please.") == .plan && DayOutReply.read("yes") == .plan)
        #expect(DayOutReply.read("Hear the next") == .next && DayOutReply.read("No") == .next)
        #expect(DayOutReply.read("Something smaller") == .smaller && DayOutReply.read("Never mind") == .stop)
        #expect(DayOutReply.read("Yes, but what about Ella's party?") == nil)
    }

    @Test func aloudItIsTwoSentencesAndSaysNothingOfTheCalendar() throws {
        let football = Self.event("Football", Self.at(9), Self.at(11), person: "Ella")
        let times = try #require(Self.times(events: [football]))
        let day = DayOut(place: Self.castle, going: [Self.ella], mode: .driving, minutes: 28, times: times, reasons: ["A dry day for it, 17°", "Ella likes castles"],
                         beenBefore: false, weather: Self.weather())
        let said = DayOutWords.spoken(day, calendar: Self.utc)
        #expect(said.hasPrefix("Thornby Castle, 28 minutes by car, because Ella likes castles. Leave at "))
        #expect(said.hasSuffix("and it looks dry at 17 degrees."))
        #expect(!said.contains("Football"))
    }

    /// A calendar may be shared: no name, allergy or price goes into it.
    @Test func theNotesSayNothingPrivate() throws {
        var day = try Self.day(Self.castle, [Self.robin, Self.juno], weather: Self.weather())
        day.cost = DayOutCost(DayOutPrices.read(Self.reply(Self.prices), seenAt: Self.at(9)), for: day, on: Self.at(10), calendar: Self.utc)
        let notes = DayOutWords.notes(day, pack: ["Water", "Towels"], calendar: Self.utc)
        #expect(notes.contains("Leave at ") && notes.contains("Bring: Water, Towels."))
        for word in ["Juno", "Robin", "milk", "£"] { #expect(!notes.contains(word)) }
    }

    @Test func somethingSmallHasTheSameShape() throws {
        func ideas(_ size: DayOutSize, _ going: [FamilyProfile], _ weather: DayOutWeather = .off, skipping: Set<String> = []) -> [SmallDay] {
            SmallDay.ideas(size, for: going, start: Self.at(10), end: Self.at(12), weather: weather.day, skipping: skipping, calendar: Self.utc)
        }
        let home = ideas(.home, [Self.ella])
        #expect(home.count == SmallDay.show && home.allSatisfy { !$0.isOutdoors && !$0.need.isEmpty })
        #expect(ideas(.nearby, [Self.ella]).allSatisfy { $0.isOutdoors })
        #expect(ideas(.nearby, [Self.ella], Self.weather(rain: 0.9)).isEmpty)
        let more = ideas(.home, [Self.ella], skipping: Set(home.map(\.title)))
        #expect(Set(more.map(\.title)).isDisjoint(with: home.map(\.title)))
        // Every idea says what it needs.
        #expect(FreeTimeIdea.all.allSatisfy { SmallDay.needs[$0.words] != nil })
    }

    // MARK: Older vaults

    @Test func anOlderVaultOpens() throws {
        let old = Data(#"{"outings":[{"id":"6F1C1E0A-0000-4000-8000-000000000001","place":{"name":"Thornby Castle","kind":"castle"},"day":"2027-04-01","who":[],"ratings":{},"asked":true}],"passes":[],"declined":[]}"#.utf8)
        let book = try JSONDecoder().decode(OutingBook.self, from: old)
        #expect(book.outings.count == 1 && book.outings[0].pack == nil && book.packs.isEmpty && book.wishes == DayOutWishes())
        let person = try JSONDecoder().decode(FamilyProfile.self, from: Data(#"{"id":"6F1C1E0A-0000-4000-8000-000000000002","name":"Juno","stage":"child"}"#.utf8))
        #expect(person.nap == nil && person.bedtime == nil)
        #expect(try JSONDecoder().decode(FamilyProfile.self, from: JSONEncoder().encode(Self.juno)) == Self.juno)
        // One this build can't read is left out, and the rest kept.
        let newer = try JSONDecoder().decode(OutingBook.self, from: Data(#"{"wishes":{"mode":"hovercraft","lunchAt":9000},"packs":[{"kind":"moonbase","added":[],"leftOut":[]}]}"#.utf8))
        #expect(newer == .empty)
    }

    /// Apple Maps gets the area and not the house, and every place that says what goes says the same.
    @Test func appleGetsTheAreaAndWhenAndTheWordsSaySo() throws {
        let words = [WhatWasSent.dayOut(weather: false).lines.joined(), HelpArea.whatGoes(.daysOut, policy: AccessPolicy(), brains: [])]
        for said in words { #expect(said.contains("your area to about a kilometre") && said.contains("the day and time you'd arrive"), "\(said)") }
        let app = try #require(try RepositoryRulesTests.swiftFiles(in: ["Shared/Model"]).first { $0.path.hasSuffix("AppModel+DaysOut.swift") }).source
        #expect(app.contains("let area = WeatherRules.area(try await familyPoint(for: .daysOut"))
    }

    /// No brain is shown a nap or a bedtime.
    @Test func noBrainSeesANap() {
        let items = ProfileBrief.items(ProfileBook(people: [Self.juno]), level: .full, now: Self.at(9), calendar: Self.utc)
        let words = items.map { $0.title + ($0.detail ?? "") }.joined()
        #expect(!words.lowercased().contains("nap") && !words.lowercased().contains("bedtime"))
    }
}
