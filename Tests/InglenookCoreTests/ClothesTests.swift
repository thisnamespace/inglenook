import Foundation
@testable import InglenookCore
import Testing

/// Children growing out of clothes. Everyone here is invented.
@Suite("Clothes") struct ClothesTests {
    let calendar = HouseTests.calendar
    let sam = FamilyProfile(name: "Sam")
    let ella = FamilyProfile(name: "Ella", stage: .child, birthMonth: 3, birthYear: 2022)
    let robin: FamilyProfile = {
        var robin = FamilyProfile(name: "Robin", stage: .child, birthMonth: 9, birthYear: 2024)
        robin.addAlsoCalled("Bobbin")
        return robin
    }()
    var profiles: ProfileBook { ProfileBook(people: [sam, ella, robin], owner: sam.id) }

    func at(_ day: String) -> Date { MealDay.date(day, calendar: calendar)!.addingTimeInterval(10 * 3_600) }
    /// Monday 4 January 2027.
    var monday: Date { at("2027-01-04") }

    func note(_ size: String, _ what: String = WornSize.clothes, for id: UUID, in book: inout ClothesBook, on day: String = "2027-01-04") {
        book.note(size, what: what, for: id, now: at(day), calendar: calendar)
    }

    // MARK: Sizes

    @Test func aSizeIsReadHoweverItIsWritten() {
        for text in ["age 4 to 5", "4-5", "4\u{2013}5 years", "Age 4-5", "4-5y", "size 4/5"] { #expect(ClothesSize(text, shoes: false).words == "age 4 to 5", "\(text)") }
        #expect(ClothesSize("6-9m", shoes: false).words == "6 to 9 months" && ClothesSize("age 5", shoes: false).words == "age 5")
        #expect(ClothesSize("size 9", shoes: true).words == "9" && ClothesSize("9.5", shoes: true).words == "9.5" && ClothesSize("9 and a half", shoes: true).words == "9.5")
        // Anything else is kept as typed.
        for text in ["Medium", "104", "M"] { #expect(ClothesSize(text, shoes: false).words == text && ClothesSize(text, shoes: false).next == nil) }
        #expect(ClothesSize("", shoes: false).words.isEmpty)
    }

    @Test func theNextSizeUp() {
        func next(_ text: String, shoes: Bool = false) -> String? { ClothesSize(text, shoes: shoes).next?.words }
        #expect(next("4-5") == "age 5 to 6" && next("7-9") == "age 9 to 11" && next("9 to 12 months") == "12 to 18 months" && next("18-24m") == "age 2 to 3")
        #expect(next("9", shoes: true) == "10" && next("9.5", shoes: true) == "10" && next("13", shoes: true) == "1")
        #expect(ClothesSize("2-3", shoes: false).isAfter(ClothesSize("18-24 months", shoes: false)) && !ClothesSize("4-5", shoes: false).isAfter(ClothesSize("4-5", shoes: false)))
        #expect(ClothesSize("1", shoes: true).isAfter(ClothesSize("13", shoes: true)) && !ClothesSize("9", shoes: true).isAfter(ClothesSize("10", shoes: true)))
    }

    @Test func thingsAreKnownByTheirLastWord() {
        #expect(ClothesKind.of("school shoes") == .shoes && ClothesKind.of("Wellies") == .shoes && ClothesKind.of("swim things") == .swim)
        #expect(ClothesKind.of("T-shirts") == .tops && ClothesKind.of("school uniform") == .school && ClothesKind.of("Clothes") == nil && ClothesKind.of("birthday") == nil)
        for kind in ClothesKind.allCases { #expect(ClothesKind.of(kind.label) == kind, "\(kind)") }
    }

    // MARK: Growing out

    @Test func somethingTooSmallIsNeededInTheNextSize() throws {
        var book = ClothesBook.empty
        note("4-5", for: ella.id, in: &book)
        note("9", WornSize.shoes, for: ella.id, in: &book)
        let need1 = book.need("pyjamas", sizeUp: true, for: ella.id)
        #expect(need1?.line == "Pyjamas, age 5 to 6")
        let need2 = book.need("wellies", sizeUp: true, for: ella.id)
        #expect(need2?.line == "Wellies, size 10")
        let need3 = book.need("tops", sizeUp: false, for: ella.id)
        #expect(need3?.line == "Tops, age 4 to 5")
        // Said again it is one line, and with no size known it says none.
        book.need("Pyjamas", sizeUp: true, for: ella.id)
        #expect(book.child(ella.id).needed.count == 3)
        let need4 = book.need("coat", sizeUp: true, for: robin.id)
        #expect(need4?.line == "Coat")
        let pyjamas = try #require(book.child(ella.id).needed.first)
        book.sizeUp(pyjamas.id, for: ella.id)
        #expect(book.child(ella.id).needed.first?.size == "age 6 to 7")
        book.got(pyjamas.id, for: ella.id)
        #expect(book.child(ella.id).needed.count == 2 && book.child(ella.id).fit(.pyjamas) == nil)
    }

    @Test func aLookThroughPutsOnlyWhatIsNeededOnTheList() {
        var book = ClothesBook.empty
        note("4-5", for: ella.id, in: &book)
        func mark(_ kind: ClothesKind, _ fit: StillFits?) { book.mark(kind, fit, for: ella.id, now: monday, calendar: calendar) }
        mark(.tops, .fine)
        mark(.trousers, .small)
        #expect(book.child(ella.id).needed.isEmpty)
        mark(.trousers, .need)
        mark(.underwear, .need)
        #expect(book.child(ella.id).needed.map(\.line) == ["Trousers, age 5 to 6", "Underwear, age 4 to 5"])
        mark(.trousers, .fine)
        #expect(book.child(ella.id).needed.map(\.what) == ["Underwear"])
    }

    @Test func tickingItOnTheShoppingListIsBought() throws {
        var vault = Vault()
        vault.profiles = profiles
        vault.house.changeClothes { $0.need("Pyjamas", sizeUp: false, for: ella.id) }
        let thing = try #require(vault.house.clothes.child(ella.id).needed.first)
        #expect(!thing.line.contains("Ella"))
        vault.meals.list.add(thing.line, reason: .added(by: nil))
        var ticked = vault.meals
        let line = try #require(ticked.list.items.first?.id)
        ticked.list.tick(line)
        vault.takeMeals(ticked, now: monday, calendar: calendar)
        #expect(vault.house.clothes.child(ella.id).needed.isEmpty)
    }

    @Test func aGiftIdeaTakesItsSizeAndLeavesTheList() throws {
        var vault = Vault()
        vault.profiles = profiles
        var book = ClothesBook.empty
        note("4-5", for: ella.id, in: &book)
        book.need("Coat", sizeUp: true, for: ella.id)
        vault.house.changeClothes { $0 = book }
        let coat = try #require(book.child(ella.id).needed.first)
        let went = vault.makeGift(of: coat, for: ella, now: monday)
        #expect(went && vault.gifts.ideas.map(\.described) == ["Coat, size age 5 to 6"])
        #expect(vault.gifts.people.map(\.profileID) == [ella.id] && vault.house.clothes.child(ella.id).needed.isEmpty)
    }

    // MARK: Put away

    @Test func aBoxIsSaidOnceWhenTheyReachItsSize() throws {
        var book = ClothesBook.empty
        note("4-5", for: ella.id, in: &book)
        let box = try book.keep(what: "", size: "5-6", isShoes: false, forWhom: ella.id, place: "Box in the loft")
        try book.keep(what: "", size: "5-6", isShoes: false, forWhom: robin.id, place: "Garage")
        #expect(book.line(profiles: profiles, now: monday, calendar: calendar) == nil)
        note("age 5 to 6", for: ella.id, in: &book)
        book.outgrown = []
        #expect(book.line(profiles: profiles, now: monday, calendar: calendar) == .putAway(box, ella))
        #expect(ClothesSays.waiting(box, for: "Ella") == "Ella is in age 5 to 6 now. Put away in that size: box in the loft.")
        book.saidWaiting(box.id, for: ella.id)
        #expect(book.line(profiles: profiles, now: monday, calendar: calendar) == nil && book.waiting(for: ella.id).count == 1)
        #expect(throws: HouseProblem.noSize) { try book.keep(what: "Coat", size: " ", isShoes: false, forWhom: nil, place: "") }
    }

    @Test func whatIsGrownOutOfIsKeptForAYoungerChildOrPassedOn() throws {
        var book = ClothesBook.empty
        note("3-4", for: ella.id, in: &book)
        #expect(book.outgrown.isEmpty)
        note("4-5", for: ella.id, in: &book)
        let old = try #require(book.outgrown.first)
        #expect(old.size == "age 3 to 4" && old.toDo == "Pass on or sell the age 3 to 4 clothes")
        #expect(book.line(profiles: profiles, now: monday, calendar: calendar) == .grownOutOf(old, ella, keepFor: robin))
        #expect(ClothesBook.younger(than: robin, in: profiles) == nil)
        book.keep(old, for: robin.id)
        #expect(book.outgrown.isEmpty && book.stored.map(\.size) == ["age 3 to 4"] && book.stored.first?.forWhom == robin.id)
        // A correction down, or something other than clothes and shoes, leaves nothing to deal with.
        note("3-4", for: ella.id, in: &book)
        note("3-4", WornSize.coat, for: ella.id, in: &book)
        note("4-5", WornSize.coat, for: ella.id, in: &book)
        #expect(book.outgrown.isEmpty)
    }

    // MARK: What home says

    @Test func shoesAreOffUntilAskedForAndThenEverySoOften() {
        var book = ClothesBook.empty
        note("9", WornSize.shoes, for: ella.id, in: &book)
        func line(_ day: String) -> ClothesLine? { book.line(profiles: profiles, now: at(day), calendar: calendar) }
        #expect(line("2028-01-10") == nil)
        book.checkShoes(everyWeeks: 8, for: ella.id, now: monday, calendar: calendar)
        #expect(line("2027-02-28") == nil && line("2027-03-01") == .shoes([ella]))
        book.shoesFit([ella.id], now: at("2027-03-01"), calendar: calendar)
        #expect(line("2027-03-02") == nil && line("2027-04-26") == .shoes([ella]))
        book.need(WornSize.shoes, sizeUp: true, for: ella.id, now: at("2027-04-26"), calendar: calendar)
        #expect(line("2027-04-27") == nil && book.child(ella.id).needed.map(\.line) == ["Shoes, size 10"])
    }

    @Test func seasonsAreSaidOnceAYearAndOnlyWhenOn() {
        var book = ClothesBook.empty
        func line(_ day: String) -> ClothesLine? { book.line(profiles: profiles, now: at(day), calendar: calendar) }
        #expect(line("2027-09-25") == nil)
        book.saysSeasons = true
        #expect(line("2027-07-01") == nil && line("2027-05-02") == .season(.summer, key: "summer 2027") && line("2027-08-10") == .season(.term, key: "term 2027"))
        #expect(line("2027-09-25") == .season(.cold, key: "cold 2027"))
        book.putAwaySeason("cold 2027")
        #expect(line("2027-09-26") == nil && line("2028-09-25") != nil)
    }

    @Test func itWaitsForADayWithNothingElseToSay() throws {
        var house = HouseBook.empty
        house.changeClothes { $0.saysSeasons = true }
        func now(_ house: HouseBook) -> HouseNow {
            house.now(list: GroceryList(), visitors: .empty, weather: [], learning: .standard, profiles: profiles, now: at("2027-09-25"), calendar: calendar)
        }
        #expect(now(house).clothes != nil && !now(house).isEmpty)
        try house.tell(about: "Nappies", everyDays: 10, now: at("2027-09-01"), calendar: calendar)
        #expect(now(house).clothes == nil && now(house).low.count == 1)
    }

    @Test func aChildsOwnDeviceHasNoneOfIt() {
        var theirs = profiles
        theirs.owner = ella.id
        #expect(ClothesBook.children(in: theirs).isEmpty && ClothesBook.children(in: profiles).map(\.name) == ["Ella", "Robin"])
        var book = ClothesBook.empty
        book.saysSeasons = true
        #expect(book.line(profiles: theirs, now: at("2027-09-25"), calendar: calendar) == nil)
        #expect(ClothesWords.read("What size is Robin?", children: ClothesBook.children(in: theirs)) == nil)
    }

    // MARK: Keeping it

    @Test func itIsListedDeletedAndOpensAnOlderVault() throws {
        var vault = Vault()
        vault.profiles = profiles
        vault.house.changeClothes { book in
            note("4-5", for: ella.id, in: &book)
            book.need("Pyjamas", sizeUp: true, for: ella.id)
            book.checkShoes(everyWeeks: 6, for: ella.id, now: monday, calendar: calendar)
        }
        try vault.house.changeClothes { try $0.keep(what: "", size: "5-6", isShoes: false, forWhom: ella.id, place: "Box in the loft") }
        let written = try JSONEncoder().encode(vault)
        #expect(try JSONDecoder().decode(Vault.self, from: written).house == vault.house)
        #expect(vault.house.clothes.listings(profiles: profiles) == [
            "Ella's sizes: Clothes, age 4 to 5", "Ella needs: Pyjamas, age 5 to 6", "What still fits Ella: Pyjamas, need more", "Ella's shoes, a look every 6 weeks",
            "Put away: age 5 to 6, box in the loft, for Ella"
        ])
        // A child's own device says only that there is something.
        var childs = profiles
        childs.owner = ella.id
        #expect(vault.house.clothes.listings(profiles: childs) == ["Clothes: kept for the grown-ups, and out of sight on a child's own device"])
        #expect(ClothesBook.empty.listings(profiles: childs).isEmpty)
        var json = try #require(JSONSerialization.jsonObject(with: written) as? [String: Any])
        var house = try #require(json["house"] as? [String: Any])
        house["clothes"] = nil
        json["house"] = house
        #expect(try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)).house.clothes == .empty)
        // Their profile goes, and so does everything about them. The box is for whoever it fits.
        vault.house.changeClothes { $0.forget(ella.id) }
        #expect(vault.house.clothes.children.isEmpty && vault.house.clothes.stored.map(\.forWhom) == [nil])
    }

    @Test func thereIsNoPlaceForAMeasureOfAChild() throws {
        var book = ClothesBook.empty
        note("4-5", for: ella.id, in: &book)
        book.checkShoes(everyWeeks: 6, for: ella.id, now: monday, calendar: calendar)
        let json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(book.child(ella.id))) as? [String: Any])
        #expect(Set(json.keys) == ["id", "sizes", "needed", "fits", "shoeWeeks", "shoesLooked"])
    }

    // MARK: Said

    func read(_ text: String) -> ClothesWords? { ClothesWords.read(text, children: [ella, robin]) }

    @Test func sizesAreTakenAsTheyAreSaid() {
        #expect(read("Ella's in age 4 to 5 now") == .size(ella.id, what: "Clothes", size: "age 4 to 5"))
        #expect(read("Ella is in 4-5 now") == .size(ella.id, what: "Clothes", size: "age 4 to 5"))
        #expect(read("Ella\u{2019}s shoes are a 9.") == .size(ella.id, what: "Shoes", size: "9"))
        #expect(read("Ella's shoes are size 9.5") == .size(ella.id, what: "Shoes", size: "9.5"))
        #expect(read("Bobbin's shoe size is 6") == .size(robin.id, what: "Shoes", size: "6"))
        #expect(read("Robin's coat is age 2 to 3") == .size(robin.id, what: "Coat", size: "age 2 to 3"))
    }

    @Test func whatIsTooSmallOrNeeded() {
        #expect(read("Ella's pyjamas are too small") == .tooSmall(ella.id, what: "pyjamas"))
        #expect(read("Ella has grown out of her school shoes") == .tooSmall(ella.id, what: "school shoes"))
        #expect(read("Ella's grown out of her coat") == .tooSmall(ella.id, what: "coat"))
        #expect(read("Robin needs more vests") == .needsMore(robin.id, what: "vests"))
        #expect(read("Ella's coat still fits") == .stillFits(ella.id, what: .coat))
        #expect(read("What size is Ella?") == .whatSize(ella.id, shoes: false))
        #expect(read("What size shoes does Ella take?") == .whatSize(ella.id, shoes: true))
        #expect(read("What does Robin need?") == .whatIsNeeded(robin.id))
    }

    @Test(arguments: ["Ella's in year 4 now", "Ella's in the garden", "Ella's birthday is on Saturday", "Ella needs new glasses", "Ella's party is too small", "Ella is 5",
                      "Is Ella in age 4 to 5?", "Sam's shoes are a 9", "Ella swims on Tuesday", "Ella's shoes are in the hall", ""])
    func whatIsNotAboutClothesIsLeftAlone(_ text: String) {
        #expect(read(text) == nil)
    }

    @Test func whatIsSaidBack() throws {
        var book = ClothesBook.empty
        note("9", WornSize.shoes, for: ella.id, in: &book)
        note("4-5", for: ella.id, in: &book)
        let box = try book.keep(what: "Winter coat", size: "4-5", isShoes: false, forWhom: nil, place: "Loft")
        let clothes = book.child(ella.id), worn = try #require(clothes.size(WornSize.clothes))
        #expect(ClothesSays.answer(size: worn, name: "Ella", waiting: [box]) == "Noted: Ella, clothes, age 4 to 5. Put away in that size: winter coat, Loft.")
        #expect(ClothesSays.answer(sizeOf: clothes, name: "Ella", shoes: true) == "Ella takes a size 9 shoe.")
        #expect(ClothesSays.answer(sizeOf: clothes, name: "Ella", shoes: false) == "Ella: shoes, size 9; clothes, age 4 to 5.")
        #expect(ClothesSays.summary(clothes) == "Age 4 to 5, shoes 9")
        #expect(ClothesSays.answer(sizeOf: .none(robin.id), name: "Robin", shoes: false) == nil && ClothesSays.answer(needs: .none(robin.id), name: "Robin") == nil)
        let asked = book.need("pyjamas", sizeUp: true, for: ella.id)
        let needed = try #require(asked)
        #expect(ClothesSays.answer(needed: needed, name: "Ella") == "Pyjamas, age 5 to 6: on what Ella needs, in The house.")
        #expect(ClothesSays.answer(needs: book.child(ella.id), name: "Ella") == "Ella needs pyjamas, age 5 to 6.")
    }
}
