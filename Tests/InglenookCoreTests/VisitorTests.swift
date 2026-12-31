import Foundation
@testable import InglenookCore
import Testing

/// People who visit, and getting ready for them. Everyone here is invented.
@Suite("People who visit") struct VisitorTests {
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }
    let thursday = "2027-01-07", friday = "2027-01-08", saturday = "2027-01-09", sunday = "2027-01-10"
    /// Thursday 7 January 2027, 10 in the morning.
    var now: Date { at("2027-01-07", 10) }

    func at(_ day: String, _ hour: Int) -> Date {
        calendar.date(bySettingHour: hour, minute: 0, second: 0, of: MealDay.date(day, calendar: calendar)!)!
    }

    func event(_ title: String, _ day: String, hour: Int? = 14) -> FamilyEvent {
        let start = at(day, hour ?? 0)
        return FamilyEvent(id: "\(title)\(day)", title: title, start: start, end: start.addingTimeInterval(hour == nil ? 86_400 : 3_600),
                           isAllDay: hour == nil, calendarID: "home")
    }

    func tags(_ words: String...) -> [ProfileTag] { words.map { ProfileTag(text: $0) } }

    /// A vault with Sam and Percy in the family and Gran visiting.
    func vault(allergies: [ProfileTag] = [], avoids: [ProfileTag] = [], haveIn: [ProfileTag] = []) throws -> (vault: Vault, gran: Visitor.ID) {
        var vault = Vault()
        try vault.profiles.addProfile(named: "Sam")
        try vault.profiles.addProfile(named: "Percy", stage: .child)
        vault.personTags = ["cal": "Sam"]
        let gran = Visitor(name: "Gran", kind: .grandparent, allergies: allergies, avoids: avoids, haveIn: haveIn)
        vault.visitors = VisitorBook(people: [gran])
        return (vault, gran.id)
    }

    // MARK: Someone who visits

    @Test func onlyTheNameIsNeededAndTheyAreNeverFamily() throws {
        var vault = Vault()
        try vault.profiles.addProfile(named: "Sam")
        vault.personTags = ["cal": "Ella"]
        let ottilie = try vault.visitors.add(named: "  Auntie\nOttilie ", kind: .regular, family: vault.familyNames)
        #expect(ottilie.name == "Auntie Ottilie")
        #expect(vault.profiles.people.map(\.name) == ["Sam"])
        #expect(vault.people == ["Ella"])
        #expect(vault.profiles.resolve("Auntie Ottilie") == nil)
        // No one is in both, by either name the family uses.
        #expect(throws: VisitorError.inTheFamily("sam")) { try vault.visitors.add(named: "sam", family: vault.familyNames) }
        #expect(throws: VisitorError.inTheFamily("Ella")) { try vault.visitors.rename(ottilie.id, to: "Ella", family: vault.familyNames) }
        #expect(throws: VisitorError.nameTaken("auntie ottilie")) { try vault.visitors.add(named: "auntie ottilie") }
        #expect(throws: VisitorError.emptyName) { try vault.visitors.add(named: " \n") }
        #expect(vault.visitors.people.count == 1)
    }

    @Test func thereIsNoPlaceForABirthDateAnAddressOrANumber() throws {
        let full = Visitor(name: "Gran", allergies: tags("nuts"), avoids: tags("pork"), haveIn: tags("Tea"), likes: tags("Jam"),
                           room: "Spare room", warmth: 20, note: "Naps", usualDays: [UsualDay(weekday: 1, count: 3)])
        let object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(full)) as? [String: Any])
        #expect(Set(object.keys) == ["id", "name", "kind", "allergies", "avoids", "haveIn", "likes", "room", "warmth", "note", "usualDays", "createdAt"])
    }

    @Test func eachPartCanBeChangedAndDeleted() throws {
        var (vault, gran) = try vault()
        let added = try vault.visitors.addTag("Oat milk", to: .haveIn, for: gran)
        let again = try vault.visitors.addTag("oat milk ", to: .haveIn, for: gran)
        #expect(added && !again)
        #expect(throws: VisitorError.tagTooLong) { try vault.visitors.addTag(String(repeating: "a", count: 41), to: .likes, for: gran) }
        vault.visitors.set(gran, kind: .regular, room: "Spare\nroom", note: String(repeating: "n", count: 300))
        let changed = try #require(vault.visitors.visitor(gran))
        #expect(changed.kind == .regular && changed.room == "Spare room" && changed.note.count == Visitor.maxNoteLength)
        vault.visitors.removeTag(changed.haveIn[0].id, from: .haveIn, for: gran)
        #expect(vault.visitors.visitor(gran)?.haveIn.isEmpty == true)
        // Deleting someone takes their visits and answers with them.
        try vault.visitors.coming(gran, on: saturday, now: now, calendar: calendar)
        vault.visitors.remove(gran)
        #expect(vault.visitors == .empty)
    }

    @Test func warmthIsOnlyAFigureKeptWithinReason() throws {
        var (vault, gran) = try vault()
        vault.visitors.setWarmth(20.6, for: gran)
        #expect(vault.visitors.visitor(gran)?.warmth == 20.5)
        vault.visitors.setWarmth(90, for: gran)
        #expect(vault.visitors.visitor(gran)?.warmth == RoomWarmth.range.upperBound)
        vault.visitors.setWarmth(nil, for: gran)
        #expect(vault.visitors.visitor(gran)?.warmth == nil)
        #expect(RoomWarmth.cleaned(.nan) == nil)
        // The Home Assistant source still says it touches nothing but the one list.
        #expect(ConnectorManifest.manifest(for: .homeAssistant).writes.contains("Nothing else in your home"))
    }

    // MARK: The vault

    @Test func anOlderVaultOpensAndANewOneComesBackWhole() throws {
        var (vault, gran) = try vault(allergies: tags("nuts"))
        try vault.visitors.coming(gran, on: saturday, until: sunday, arrives: 900, now: now, calendar: calendar)
        vault.visitors.noteSeen = true
        let data = try JSONEncoder().encode(vault)
        let whole = try JSONDecoder().decode(Vault.self, from: data)
        #expect(whole.visitors == vault.visitors)
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["visitors"] = nil
        let older = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(older.visitors == .empty)
        #expect(older.profiles == vault.profiles)
        // A person written with only an id and a name.
        let bare = Data(#"{"people":[{"id":"11111111-1111-1111-1111-111111111111","name":"Robin"}]}"#.utf8)
        let book = try JSONDecoder().decode(VisitorBook.self, from: bare)
        #expect(book.people.first?.kind == .friend && book.people.first?.allergies.isEmpty == true && !book.noteSeen)
    }

    /// An allergy this version can't read is never dropped without a word: the file is put aside.
    @Test func whatCannotBeReadIsNoticedAndNotLost() throws {
        let (vault, _) = try vault(allergies: tags("nuts"))
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(vault)) as? [String: Any])
        var book = try #require(object["visitors"] as? [String: Any])
        var person = try #require((book["people"] as? [[String: Any]])?.first)
        person["allergies"] = [["kind": "nuts"]]
        book["people"] = [person]
        object["visitors"] = book
        let read = try VaultCrypto.read(plain: JSONSerialization.data(withJSONObject: object))
        #expect(read.lost == ["visitors"])
        #expect(VaultLoss.sections["visitors"] != nil)
    }

    // MARK: Coming

    @Test func comingIsADayAndNeverOneGone() throws {
        var (vault, gran) = try vault()
        let visit = try vault.visitors.coming(gran, on: saturday, until: sunday, arrives: 15 * 60 + 30, now: now, calendar: calendar)
        #expect(visit.covers(sunday) && !visit.covers(friday))
        // Lunch is over by the time they arrive, on the first day only.
        #expect(!visit.covers(saturday, .lunch) && visit.covers(saturday, .dinner) && visit.covers(sunday, .lunch))
        // Said again for the same day: changed, not doubled.
        try vault.visitors.coming(gran, on: saturday, now: now, calendar: calendar)
        #expect(vault.visitors.visits.count == 1 && vault.visitors.visits[0].lastDay == nil)
        #expect(throws: VisitorError.dayGone) { try vault.visitors.coming(gran, on: "2027-01-06", now: now, calendar: calendar) }
        #expect(throws: VisitorError.badDay) { try vault.visitors.coming(gran, on: "2029-01-06", now: now, calendar: calendar) }
        #expect(throws: VisitorError.badDay) { try vault.visitors.coming(gran, on: "Saturday", now: now, calendar: calendar) }
        #expect(throws: VisitorError.endsBeforeItStarts) { try vault.visitors.coming(gran, on: saturday, until: friday, now: now, calendar: calendar) }
        #expect(throws: VisitorError.noSuchVisitor) { try vault.visitors.coming(UUID(), on: saturday, now: now, calendar: calendar) }
    }

    @Test func aVisitIsDroppedSixMonthsAfterItEnds() throws {
        var (vault, gran) = try vault()
        try vault.visitors.coming(gran, on: saturday, now: now, calendar: calendar)
        vault.visitors.dropOld(now: at("2027-07-01", 9), calendar: calendar)
        #expect(vault.visitors.visits.count == 1)
        vault.visitors.dropOld(now: at("2027-07-20", 9), calendar: calendar)
        #expect(vault.visitors.visits.isEmpty)
        #expect(vault.visitors.answered.isEmpty)
    }

    @Test(arguments: [("Gran for lunch", true), ("Gran's coming to stay", true), ("Gran\u{2019}s here", true), ("Pick up Gran", true), ("Tea with GRAN", true),
                      ("Lunch at Gran's", false), ("Gran's birthday", false), ("Call Gran", false), ("Visit Gran", false), ("Gran's boiler man", false),
                      ("Grandad for lunch", false), ("Buy gran a card", false), ("Swimming", false)])
    func onlyATitleThatSoundsLikeComingIsOffered(title: String, offered: Bool) {
        #expect(VisitMention.says("Gran", isComingIn: title) == offered, "\(title)")
    }

    @Test func anEventIsOfferedOnceAndNothingIsAssumed() throws {
        var (vault, gran) = try vault()
        let events = [event("Gran for lunch", saturday, hour: 12), event("Gran", saturday, hour: 18), event("Gran here", sunday, hour: nil)]
        let offers = vault.visitOffers(in: events, now: now, calendar: calendar)
        #expect(offers.map(\.day) == [saturday, sunday])
        #expect(offers.first?.arrives == 12 * 60 && offers.last?.arrives == nil && offers.last?.lastDay == nil)
        // Looking changes nothing.
        #expect(vault.visitors.visits.isEmpty)
        // No: not asked again for that day, by any event. Yes: a visit, with the day and time only.
        vault.visitors.dismiss(offers[0])
        try vault.accept(offers[1], now: now, calendar: calendar)
        #expect(vault.visitOffers(in: events, now: now, calendar: calendar).isEmpty)
        #expect(vault.visitors.visits.map(\.day) == [sunday])
        #expect(vault.visitors.visits.first?.visitorID == gran)
        let kept = String(decoding: try JSONEncoder().encode(vault.visitors), as: UTF8.self)
        #expect(!kept.contains("lunch") && !kept.contains("Gran here"))
    }

    @Test func whatIsNotOfferedIsLeftAlone() throws {
        var (vault, _) = try vault()
        var cancelled = event("Gran for tea", saturday)
        cancelled.cancelled = true
        var gone = event("Gran for tea", "2027-01-06")
        #expect(vault.visitOffers(in: [cancelled, gone], now: now, calendar: calendar).isEmpty)
        // A calendar that is Only me is left out.
        gone = event("Gran for tea", saturday)
        gone.calendarID = "private"
        vault.onlyMe.calendars.insert("private")
        #expect(vault.visitOffers(in: [gone], now: now, calendar: calendar).isEmpty)
        // A visitor with the first name of someone in the family isn't looked for by it.
        try vault.visitors.add(named: "Sam Okafor", family: vault.familyNames)
        #expect(vault.visitOffers(in: [event("Sam swimming", saturday)], now: now, calendar: calendar).isEmpty)
        #expect(vault.visitOffers(in: [event("Sam Okafor for tea", saturday)], now: now, calendar: calendar).count == 1)
        // With no one who visits there is nothing to look for.
        #expect(Vault().visitCard(events: [event("Gran for tea", saturday)], now: now, calendar: calendar) == nil)
    }

    // MARK: Getting ready

    @Test func theirUsualThingsSkipWhatIsThere() throws {
        var (vault, gran) = try vault(haveIn: tags("Oat milk", "Teabags", "Marmalade"))
        try vault.visitors.addTag("Ginger beer", to: .likes, for: gran)
        vault.meals.list.add("oat milk", reason: .added(by: nil))
        vault.meals.addToCupboard("Teabags")
        let visit = try vault.visitors.coming(gran, on: saturday, now: now, calendar: calendar)
        let plan = try #require(vault.visitPlan(visit.id))
        #expect(plan.toAdd == ["Marmalade"])
        #expect(plan.onTheList == ["Oat milk"] && plan.inTheCupboard == ["Teabags"])
        #expect(plan.alsoLike == ["Ginger beer"])
        // Working it out adds nothing. The tap does, once, and checks the list again.
        #expect(vault.meals.list.items.count == 1)
        let added = vault.getReady(visit.id, adding: ["Marmalade", "marmalade", "Oat milk", " "], eating: [])
        #expect(added == ["Marmalade"])
        #expect(vault.meals.list.items.map(\.name) == ["oat milk", "Marmalade"])
        #expect(vault.meals.list.items.allSatisfy { $0.reasons == [.added(by: nil)] })
        #expect(vault.visitors.visits[0].bought == ["Marmalade"] && vault.visitors.visits[0].isReady)
        // Bought and ticked off, it isn't asked for again for this visit.
        vault.meals.list.removeTicked()
        vault.meals.list.items.removeAll()
        #expect(vault.visitPlan(visit.id)?.toAdd == ["Oat milk"])
    }

    /// A vault with a cottage pie planned for Saturday's dinner, for Sam and Percy.
    func withPie(allergies: [ProfileTag] = [], avoids: [ProfileTag] = []) throws -> (vault: Vault, gran: Visitor.ID, pie: Dish) {
        var (vault, gran) = try vault(allergies: allergies, avoids: avoids)
        let recipe = Recipe(title: "Cottage pie", serves: 2, ingredients: [
            Ingredient(name: "beef mince", amount: 400, unit: .gram), Ingredient(name: "butter", amount: 50, unit: .gram),
        ])
        try vault.meals.save(recipe)
        let pie = Dish(recipeID: recipe.id, title: "Cottage pie", eaters: vault.profiles.people.map(\.id))
        vault.meals.plan.add(pie, on: saturday, at: .dinner)
        vault.meals.plan.add(Dish(title: "Toast", eaters: vault.profiles.people.map(\.id)), on: saturday, at: .breakfast)
        return (vault, gran, pie)
    }

    @Test func anAllergyComesFirstAndIsNeverSoftened() throws {
        var (vault, gran, pie) = try withPie(allergies: tags("dairy"), avoids: tags("beef"))
        vault.meals.plan.add(Dish(title: "Peas", eaters: vault.profiles.people.map(\.id)), on: friday, at: .dinner)
        let visit = try vault.visitors.coming(gran, on: saturday, arrives: 12 * 60, now: now, calendar: calendar)
        let plan = try #require(vault.visitPlan(visit.id))
        #expect(plan.visitor.allergyLine == "Allergic to dairy")
        // Only the day they come, and nothing over before they arrive.
        #expect(plan.meals.map(\.id) == ["\(saturday)/dinner"])
        #expect(plan.dishes.map(\.id) == [pie.id])
        // The same words, as strongly, as for someone in the family.
        #expect(plan.dishes[0].allergies.map(\.text) == ["Gran: butter contains milk (dairy)."])
        #expect(plan.dishes[0].isSerious)
        #expect(plan.dishes[0].avoids == ["Gran doesn't have beef: beef mince."])
        // Another dish with only a dislike in it comes after.
        vault.meals.plan.add(Dish(title: "Beef soup", eaters: []), on: saturday, at: .lunch)
        #expect(vault.visitPlan(visit.id)?.dishes.first?.isSerious == true)
        #expect(!plan.nothingFound)
    }

    @Test func aDishWithNoRecipeIsNotCheckedAndNothingFoundIsNotSafe() throws {
        var (vault, gran, pie) = try withPie(allergies: tags("nuts"))
        let visit = try vault.visitors.coming(gran, on: saturday, arrives: 12 * 60, now: now, calendar: calendar)
        #expect(vault.visitPlan(visit.id)?.nothingFound == true)
        vault.meals.plan.remove(dish: pie.id)
        vault.meals.plan.add(Dish(title: "Takeaway", eaters: []), on: saturday, at: .dinner)
        let plan = try #require(vault.visitPlan(visit.id))
        #expect(plan.serious.first?.allergies.first?.text == "Gran: Takeaway has no recipe, so it isn't checked for nuts.")
        #expect(!plan.nothingFound)
    }

    @Test(arguments: [("pork", "Bacon pasta", true), ("no pork", "Bacon pasta", true), ("vegetarian", "Chicken pie", true), ("meat", "Lamb stew", true),
                      ("mushrooms", "Mushroom risotto", true), ("dairy", "Cheese toastie", true), ("vegetarian", "Tomato soup", false),
                      ("pork", "Chicken pie", false), ("mushrooms", "Tomato soup", false)])
    func whatTheyDoNotEatIsFound(avoid: String, title: String, found: Bool) throws {
        var (vault, gran) = try vault(avoids: tags(avoid))
        vault.meals.plan.add(Dish(title: title, eaters: []), on: saturday, at: .dinner)
        let visit = try vault.visitors.coming(gran, on: saturday, now: now, calendar: calendar)
        let dishes = try #require(vault.visitPlan(visit.id)).dishes
        #expect(dishes.isEmpty != found, "\(avoid) in \(title)")
        #expect(dishes.allSatisfy { !$0.isSerious })
        if avoid == "no pork" { #expect(dishes.first?.avoids == ["Gran doesn't have pork: Bacon pasta."]) }
        if avoid == "vegetarian", found { #expect(dishes.first?.avoids == ["Gran is vegetarian: Chicken pie."]) }
    }

    @Test func countedInBuysForOneMoreAndStaysOutOfThePlan() throws {
        var (vault, gran, _) = try withPie()
        let visit = try vault.visitors.coming(gran, on: saturday, now: now, calendar: calendar)
        let before = vault.meals.plan
        func mince() -> Double? {
            vault.meals.proposal(for: [saturday], people: vault.profiles.people, visitors: vault.visitors).needs.toBuy
                .first { $0.name == "Beef mince" }?.amount.grams
        }
        // Sam has a portion and Percy half, of a recipe for two.
        #expect(mince() == 300)
        #expect(vault.visitPlan(visit.id)?.meals.allSatisfy { !$0.countedIn } == true)
        // A meal that isn't theirs to be counted in for is ignored.
        vault.getReady(visit.id, adding: [], eating: ["\(saturday)/dinner", "\(sunday)/dinner"])
        #expect(vault.visitors.visits[0].eating == ["\(saturday)/dinner"])
        #expect(mince() == 500)
        #expect(vault.meals.plan == before)
        #expect(vault.visitorLines(on: saturday).map(\.text) == ["Gran is coming, and is counted in for dinner"])
        #expect(vault.visitorLines(on: sunday).isEmpty)
        // A dish for everyone, with nobody ticked, is cooked as it stands and one more.
        var dish = try #require(before.meal(on: saturday, at: .dinner)?.dishes.first)
        dish.eaters = []
        vault.meals.plan.set([dish], on: saturday, at: .dinner)
        #expect(mince() == 600)
        // And they go with the visit.
        vault.visitors.removeVisit(visit.id)
        #expect(mince() == 400)
    }

    @Test func oneCardInTheDaysBeforeUntilItIsDealtWith() throws {
        var (vault, gran) = try vault(haveIn: tags("Oat milk"))
        let visit = try vault.visitors.coming(gran, on: "2027-01-12", now: now, calendar: calendar)
        #expect(vault.visitCard(events: [], now: now, calendar: calendar) == nil)
        let near = at(sunday, 9)
        guard case .ready(let plan)? = vault.visitCard(events: [event("Gran again", "2027-01-13")], now: near, calendar: calendar) else {
            Issue.record("No card two days before")
            return
        }
        #expect(plan.id == visit.id && plan.toAdd == ["Oat milk"])
        var putAway = vault
        putAway.putAwayVisit(visit.id)
        #expect(putAway.visitCard(events: [], now: near, calendar: calendar) == nil)
        vault.getReady(visit.id, adding: plan.toAdd, eating: [])
        #expect(vault.visitCard(events: [], now: near, calendar: calendar) == nil)
        // With that done, an event may be asked about.
        guard case .offer(let offer)? = vault.visitCard(events: [event("Gran again", "2027-01-13")], now: near, calendar: calendar) else {
            Issue.record("No offer")
            return
        }
        #expect(offer.day == "2027-01-13")
    }

    @Test func theCardIsOneWarningAndOneButton() throws {
        var (vault, gran) = try vault(allergies: tags("nuts"), haveIn: tags("Oat milk", "Ginger beer"))
        let visit = try vault.visitors.coming(gran, on: saturday, now: now, calendar: calendar)
        let plan = try #require(vault.visitPlan(visit.id))
        #expect(plan.warning == "Allergic to nuts" && plan.addWords == "Add oat milk and ginger beer")
        vault.getReady(visit.id, adding: plan.toAdd, eating: [])
        #expect(vault.visitPlan(visit.id)?.addWords == nil && vault.visitPlan(visit.id)?.warning == "Allergic to nuts")

        let long = Visitor(name: "Robin", kind: .friend, haveIn: tags("Oat milk", "Tea", "Jam", "Crumpets"))
        let more = VisitPlan(visit: Visit(visitorID: long.id, day: saturday), visitor: long, book: .empty)
        #expect(more.warning == nil && more.addWords == "Add oat milk and 3 more")

        // A dish they can't have is named on it, in the check's own words.
        var (dinner, guest, _) = try withPie(allergies: tags("dairy"))
        let coming = try dinner.visitors.coming(guest, on: saturday, now: now, calendar: calendar)
        let warning = try #require(dinner.visitPlan(coming.id)?.warning)
        #expect(warning.hasPrefix("Allergic to dairy. Cottage pie. Gran: butter contains milk (dairy)."))
    }

    @Test func anAllergyInADishPlannedSinceBringsTheCardBack() throws {
        var (vault, gran, _) = try withPie(allergies: tags("dairy"))
        let visit = try vault.visitors.coming(gran, on: saturday, now: now, calendar: calendar)
        vault.putAwayVisit(visit.id)
        #expect(vault.visitCard(events: [], now: now, calendar: calendar) == nil)
        vault.meals.plan.add(Dish(title: "Cheese board", eaters: []), on: saturday, at: .lunch)
        guard case .ready(let plan)? = vault.visitCard(events: [], now: now, calendar: calendar) else {
            Issue.record("The new dish wasn't said")
            return
        }
        #expect(plan.serious.contains { $0.title == "Cheese board" })
        #expect(vault.visitorDishes(on: saturday, at: .lunch).contains { $0.isSerious })
        #expect(vault.visitorLines(on: saturday).first?.checkAllergies == true)
    }

    // MARK: Learning

    @Test func theSwitchStartsAtAskMeAndCanOnlyAskOrStop() {
        #expect(LearningSettings.standard.mode(for: .visits) == .askMe)
        #expect(LearningSource.visits.modes == [.off, .askMe])
        #expect(!LearningSource.visits.name.isEmpty && !LearningSource.visits.phrase.isEmpty)
    }

    @Test func aDayTheyOftenComeIsCountedAndOnlyTheFactIsKept() throws {
        var (vault, gran) = try vault()
        // Three Sundays, two events on one of them, and one Wednesday.
        let past = [event("Gran for lunch", "2026-12-13"), event("Gran", "2026-12-13", hour: 18), event("Gran here", "2026-12-20"),
                    event("Gran for tea", "2027-01-03"), event("Gran for tea", "2026-12-23"), event("Lunch at Gran's", "2026-12-30")]
        let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        #expect(vault.visitorSuggestions(for: gran, pastEvents: Array(past.prefix(3)), now: now, calendar: calendar).isEmpty)
        let found = vault.visitorSuggestions(for: gran, pastEvents: past, now: now, calendar: calendar)
        #expect(found.count == 1)
        #expect(found.first?.sentence(weekdays: weekdays).hasPrefix("Gran often comes on a Sunday: 3 times lately, going by the visits here and the names in your calendar") == true)
        // Off, nothing is counted.
        var off = vault
        off.policy.learning.set(.off, for: .visits)
        #expect(off.visitorSuggestions(for: gran, pastEvents: past, now: now, calendar: calendar).isEmpty)
        // No is for good.
        var no = vault
        no.visitors.dismiss(try #require(found.first))
        #expect(no.visitorSuggestions(for: gran, pastEvents: past, now: now, calendar: calendar).isEmpty)
        // Yes keeps the day, with where it came from, and none of the events.
        try vault.visitors.keep(try #require(found.first), now: now)
        let day = try #require(vault.visitors.visitor(gran)?.usualDays.first)
        #expect(day.weekday == 1 && day.provenance == "Learned from their visits, 3 of them")
        let kept = String(decoding: try JSONEncoder().encode(vault.visitors), as: UTF8.self)
        #expect(!kept.contains("lunch") && !kept.contains("2026-12"))
        #expect(vault.visitorSuggestions(for: gran, pastEvents: past, now: now, calendar: calendar).isEmpty)
        #expect(vault.visitors.likelyDay(for: gran, now: now, calendar: calendar) == sunday)
        vault.visitors.removeUsualDay(1, for: gran)
        #expect(vault.visitors.likelyDay(for: gran, now: now, calendar: calendar) == friday)
        // It never becomes a fact a brain could see.
        #expect(vault.memory.isEmpty)
    }

    @Test func aThingBoughtForTwoVisitsIsOfferedAsAUsual() throws {
        var (vault, gran) = try vault(haveIn: tags("Tea"))
        for day in [friday, saturday] {
            let visit = try vault.visitors.coming(gran, on: day, now: now, calendar: calendar)
            #expect(vault.visitorSuggestions(for: gran, now: now, calendar: calendar).isEmpty)
            vault.getReady(visit.id, adding: ["Ginger beer", "Tea"], eating: [])
            vault.meals.list.items.removeAll()
        }
        let found = vault.visitorSuggestions(for: gran, now: now, calendar: calendar)
        #expect(found.map(\.what) == [.haveIn("Ginger beer", times: 2)])
        try vault.visitors.keep(try #require(found.first), now: now)
        let tag = try #require(vault.visitors.visitor(gran)?.haveIn.last)
        #expect(tag.text == "Ginger beer" && tag.provenance == "Learned from their visits")
        #expect(vault.visitorSuggestions(for: gran, now: now, calendar: calendar).isEmpty)
    }

    // MARK: Privacy

    @Test func aVisitorsNameGoesToACloudBrainAsALabel() async throws {
        var (vault, _) = try vault()
        try vault.visitors.add(named: "Auntie Ottilie", family: vault.familyNames)
        vault.shield.checksWithModel = false
        let shield = try #require(vault.cloudShield(for: .claude))
        let clean = try await shield.clean(CloudWords(question: "What shall I cook for Auntie Ottilie and Gran? Ottilie is here at six."), model: nil)
        #expect(!clean.words.question.contains("Ottilie") && !clean.words.question.contains("Gran"))
        #expect(clean.restoring.unmasking(clean.words.question).contains("Auntie Ottilie and Gran"))
        let toAnApp = try vault.appShield().plainClean(CloudWords(question: "Is Ottilie coming?"))
        #expect(!toAnApp.words.question.contains("Ottilie"))
        #expect(!vault.nameMask.masking("Gran and Ottilie").contains("Gran"))
        // The family's own labels don't move when someone is added.
        #expect(vault.nameMask.masking("Percy") == NameMask(profiles: vault.profiles, people: vault.people).masking("Percy"))
        // A web search only ever says "someone".
        let people = vault.webSearchPeople(query: "cake for Ottilie", now: now, calendar: calendar)
        #expect(people.contains { $0.names == ["Ottilie"] && $0.description == "someone" })
    }

    @Test func nothingAboutAVisitorLeavesThisDeviceOrTheLock() throws {
        var (vault, gran) = try vault(allergies: tags("CANARY-allergy"), haveIn: tags("CANARY-thing"))
        vault.visitors.set(gran, room: "CANARY-room", note: "CANARY-note")
        vault.briefing = BriefingSettings(level: .details)
        try vault.visitors.coming(gran, on: friday, now: now, calendar: calendar)
        // Not kept in step with other devices, whatever is added there.
        #expect(!OwnDeviceSection.allCases.map(\.rawValue).contains("visitors"))
        for data in try vault.ownDeviceRecords().values {
            let text = String(decoding: data, as: UTF8.self)
            #expect(!text.contains("CANARY") && !text.contains("Gran"))
        }
        // Not outside the lock, at the fullest level.
        let outside = String(decoding: try JSONEncoder().encode(vault.lockScreenSettings), as: UTF8.self)
        #expect(!outside.contains("CANARY") && !outside.contains("Gran"))
        #expect(NeverOutside.Kind.allCases.contains(.visitors))
        // Not in what a brain is told or shown.
        for connector in ConnectorID.allCases { vault.policy.set(Grant(access: .readWrite, cloudVisibility: .full), for: connector) }
        let told = PromptBuilder.system(policy: vault.policy, people: vault.people, now: now, timeZone: calendar.timeZone)
        #expect(!told.contains("CANARY") && !told.contains("Gran"))
        let shown = ProfileBrief.items(vault.profiles, policy: vault.policy, leavesDevice: false, yourKey: true, now: now, calendar: calendar)
        #expect(!shown.contains { "\($0.title) \($0.detail ?? "")".contains("CANARY") })
        // It is in the encrypted copy for a new phone, which only the family can open.
        #expect(vault.forAnotherDevice().visitors == vault.visitors)
    }

    @Test func aFreshInstallStillReachesNothingAndShowsNoCard() {
        #expect(Vault.fresh.visitors == .empty)
        #expect(Vault.fresh.visitCard(events: [event("Gran for tea", saturday)], now: now, calendar: calendar) == nil)
        #expect(!ToolDescriptor.all.contains { $0.id == VisitBuild.tool && Vault.fresh.policy.allows($0.effect, on: $0.connector) })
    }

    // MARK: From Ask

    @Test func sayingItInAskOnlyEverWaitsForATap() throws {
        var (vault, gran) = try vault(allergies: tags("nuts"))
        let action = ProposedAction(tool: VisitBuild.tool, arguments: ["name": "gran", "day": saturday])
        #expect(ActionValidator.decide(action, policy: vault.policy, from: .onDeviceBrain) != .needsConfirmation)
        vault.policy.set(Grant(access: .readWrite, approvals: [VisitBuild.tool: .allowAndTell], cloudMayAct: true), for: .profiles)
        for proposer in [Proposer.onDeviceBrain, .cloudBrain, .skill, .macApp, .pastedAnswer] {
            #expect(ActionValidator.decide(action, policy: vault.policy, from: proposer) == .needsConfirmation)
        }
        let build = try VisitBuild(from: action.arguments, book: vault.visitors, now: now, calendar: calendar)
        #expect(build.visitor.id == gran && build.day == saturday)
        #expect(build.sentence(calendar: calendar) == "Put down that Gran is coming on Sat 9 Jan")
        // What is said afterwards may be read by a cloud brain, so it has nothing noted about them.
        #expect(!build.done(calendar: calendar).contains("nut"))
        // The label a cloud brain was given comes back as the name.
        let masked = vault.nameMask.masking(ProposedAction(tool: VisitBuild.tool, arguments: ["name": "Gran", "day": saturday]))
        #expect(masked.arguments["name"] != "Gran")
        #expect(vault.nameMask.unmasking(masked).arguments["name"] == "Gran")
    }

    @Test func aBrainCanNameNoOneNew() throws {
        var (vault, _) = try vault()
        func build(_ name: String, _ day: String) throws -> VisitBuild {
            try VisitBuild(from: ["name": name, "day": day], book: vault.visitors, now: now, calendar: calendar)
        }
        #expect(throws: VisitBuild.Problem.unknown("Robin")) { try build("Robin", saturday) }
        #expect(throws: VisitBuild.Problem.noName) { try build(" ", saturday) }
        #expect(throws: VisitBuild.Problem.badDay) { try build("Gran", "next week") }
        #expect(throws: VisitBuild.Problem.dayGone) { try build("Gran", "2027-01-01") }
        // A short name two visitors share names neither.
        try vault.visitors.add(named: "Robin Hart")
        let robin = try build("Robin", saturday)
        #expect(robin.visitor.name == "Robin Hart")
        try vault.visitors.add(named: "Robin Vale")
        #expect(throws: VisitBuild.Problem.unknown("Robin")) { try build("Robin", saturday) }
    }
}
