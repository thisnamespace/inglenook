import Foundation
import Testing
@testable import InglenookCore
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// Keeping your place across a lock. The photo ids are invented.
@Suite("Kept place")
struct KeptPlaceTests {
    static let saved = Date(timeIntervalSince1970: 1_798_000_000)

    static func photo(_ id: String, minute: Double = 0) -> PhotoFacts {
        PhotoFacts(id: id, created: saved.addingTimeInterval(minute * 60))
    }

    static let looks = KeptLooks(
        nearDuplicates: [.init(kept: ["a"], extras: ["b", "c"]), .init(kept: ["d"], extras: ["e"])],
        blurry: ["f"], photos: 120, compared: 6, seconds: 4.2, skippedInICloud: 1)

    static let place = KeptPlace(
        savedAt: saved,
        cleanUp: CleanUpPlace(chosen: ["b", "f"], looks: looks,
                              gallery: KeptGallery(title: "3 similar", ids: ["a", "b", "c"], isSet: true, current: "b")))

    @Test func lastsADayThenExpires() {
        #expect(!Self.place.isExpired(now: Self.saved.addingTimeInterval(23 * 60 * 60)))
        #expect(Self.place.isExpired(now: Self.saved.addingTimeInterval(24 * 60 * 60)))
        // Dated well in the future: a wrong clock, so not trusted to expire later.
        #expect(Self.place.isExpired(now: Self.saved.addingTimeInterval(-2 * 60 * 60)))
    }

    /// With nothing ticked and no look through the photos going, Clean up has nothing to lose, so a lock leads to
    /// Home's day and nothing opens.
    @Test func cleanUpIsKeptOnlyForSomethingUnsaved() {
        #expect(!CleanUpPlace.isWorthKeeping(chosen: 0, isLooking: false))
        #expect(CleanUpPlace.isWorthKeeping(chosen: 1, isLooking: false))
        #expect(CleanUpPlace.isWorthKeeping(chosen: 0, isLooking: true))
    }

    @Test func savedInTheVaultAndReadBack() throws {
        var vault = Vault()
        vault.keptPlace = Self.place
        let data = try JSONEncoder().encode(vault)
        let back = try JSONDecoder().decode(Vault.self, from: data)
        #expect(back.keptPlace == Self.place)
    }

    @Test func anOlderVaultOpensWithNoKeptPlace() throws {
        let data = try JSONEncoder().encode(Vault())
        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["keptPlace"] = nil
        let back = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(back.keptPlace == nil)
    }

    @Test func oneThisBuildCantReadIsDroppedNotTheVault() throws {
        let data = try JSONEncoder().encode(Vault())
        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["keptPlace"] = ["savedAt": "not a date"]
        let back = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(back.keptPlace == nil)
    }

    @Test func staysOnThisDevice() {
        var vault = Vault()
        vault.keptPlace = Self.place
        #expect(vault.forAnotherDevice().keptPlace == nil)
    }

    @Test func keepsPhotoIdsOnly() throws {
        let json = try #require(String(data: JSONEncoder().encode(Self.place), encoding: .utf8))
        // No dates, places or pixels of any photo: only the moment it was saved.
        for word in ["created", "pixels", "image", "location", "featurePrint", "sharpness"] {
            #expect(!json.contains(word))
        }
    }

    @Test func findingsComeBackFromTheLibraryAsItIsNow() {
        // "c" was deleted meanwhile, and "d", the only photo its set kept, is gone too.
        let facts = Dictionary(uniqueKeysWithValues: ["a", "b", "e", "f"].map { ($0, Self.photo($0)) })
        let found = Self.looks.findings(facts: facts)
        #expect(found.nearDuplicates.map { $0.kept.map(\.id) } == [["a"]])
        #expect(found.nearDuplicates.map { $0.extras.map(\.id) } == [["b"]])
        #expect(found.blurry.map(\.id) == ["f"])
    }

    @Test func madeFromAFinishedScan() {
        let findings = PhotoLookFindings(
            nearDuplicates: [SimilarShots(kept: [Self.photo("a")], extras: [Self.photo("b", minute: 1)])],
            blurry: [Self.photo("f")])
        let kept = KeptLooks(findings, summary: PhotoScanSummary(photos: 50, compared: 2, seconds: 1), skippedInICloud: 0)
        #expect(kept.ids == ["a", "b", "f"])
        #expect(kept.summary.photos == 50)
    }

    @Test func listedInWhatInglenookKnows() {
        #expect(Self.place.listing == "Clean up, 2 photos ticked, 4 near-duplicates and blurry shots found")
        #expect(KeptPlace(savedAt: Self.saved).listing == "Nothing")
    }

    // MARK: Ask, forms and the meal week

    static let start = saved.addingTimeInterval(3 * 24 * 60 * 60)
    static let event = KeptEvent(existingID: nil, title: "Swimming for Ella", location: "Leisure centre", isAllDay: false,
                                 start: start, end: start.addingTimeInterval(3600), person: "Ella", calendarID: "cal-1")
    static let reminder = KeptReminder(existingID: "rem-1", person: nil, title: "Put the bins out", hasDue: true,
                                       hasTime: false, due: start, repeats: .weekly, listID: "list-1")
    static let recipe = KeptRecipe(recipeID: nil, title: "Fish pie", serves: 4, minutes: "45",
                                   ingredients: "400 g white fish\n1 kg potatoes", steps: "", tags: "")
    static let ella = UUID(uuidString: "00000000-0000-0000-0000-00000000E11A")!
    static let robin = UUID(uuidString: "00000000-0000-0000-0000-0000000000B1")!
    static let week = MealWeekPlace(
        week: "2027-01-04", slot: KeptMealSlot(day: "2027-01-05", slot: .dinner),
        dish: KeptDish(dishID: nil, draft: Dish(title: "Sausage and mash", eaters: [ella, robin]),
                       swap: KeptSwap(swapID: nil, title: "Veggie sausages", eaters: [robin], without: "sausages",
                                      with: "2 veggie sausages")))
    static let everything = KeptPlace(savedAt: saved, askDraft: "What's on at the weekend for", form: .event(event),
                                      mealWeek: week)

    @Test func eachPartIsKeptAndReadBack() throws {
        for form in [KeptForm.event(Self.event), .reminder(Self.reminder), .recipe(Self.recipe)] {
            var vault = Vault()
            vault.keptPlace = KeptPlace(savedAt: Self.saved, askDraft: "Is Robin free on", form: form, mealWeek: Self.week)
            let back = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
            #expect(back.keptPlace == vault.keptPlace)
        }
    }

    @Test func anyPartMakesItNotEmpty() {
        #expect(KeptPlace(savedAt: Self.saved).isEmpty)
        #expect(!KeptPlace(savedAt: Self.saved, askDraft: "When is").isEmpty)
        #expect(!KeptPlace(savedAt: Self.saved, form: .recipe(Self.recipe)).isEmpty)
        #expect(!KeptPlace(savedAt: Self.saved, mealWeek: MealWeekPlace(week: "2027-01-04")).isEmpty)
    }

    /// The one thing that comes back with nothing unsaved: in a shop the phone sleeps and wakes all the time.
    @Test func theShoppingListComesBackForTwoHours() throws {
        let place = KeptPlace(savedAt: Self.saved, shoppingAt: Self.saved)
        #expect(!place.isEmpty && !place.holdsUnsaved && place.listings == ["The shopping list was open"])
        #expect(place.bringsBackShopping(now: Self.saved.addingTimeInterval(119 * 60)))
        #expect(!place.bringsBackShopping(now: Self.saved.addingTimeInterval(120 * 60)))
        #expect(!place.bringsBackShopping(now: Self.saved.addingTimeInterval(-2 * 60 * 60)))
        #expect(!KeptPlace(savedAt: Self.saved).bringsBackShopping(now: Self.saved))
        // A time is all that is kept, and it is read back.
        let data = try JSONEncoder().encode(place)
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(json.keys) == ["savedAt", "shoppingAt"])
        #expect(try JSONDecoder().decode(KeptPlace.self, from: data) == place)
    }

    @Test func theShoppingListNeverPutsAwayWhatIsUnsaved() {
        let now = Self.saved.addingTimeInterval(60 * 60)
        let kept = KeptPlace(savedAt: now, shoppingAt: now).keeping(Self.everything, now: now)
        #expect(kept?.form == Self.everything.form && kept?.askDraft == Self.everything.askDraft && kept?.shoppingAt == now)
        #expect(kept?.savedAt == Self.saved)
        let typed = KeptPlace(savedAt: now, askDraft: "Is there milk", shoppingAt: now).withoutPrivateChat()
        #expect(typed.askDraft == nil && typed.bringsBackShopping(now: now))
    }

    /// What opens again does so on the tab it was on, kept as that tab's plain name.
    @Test func theTabItWasOnIsKeptWithIt() throws {
        for tab in [MainPlace.home, .calendar, .everyday, .family, .settings] {
            var vault = Vault()
            vault.keptPlace = KeptPlace(savedAt: Self.saved, form: .event(Self.event), tab: tab)
            let back = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
            #expect(back.keptPlace == vault.keptPlace && back.keptPlace?.tab == tab)
        }
        let place = KeptPlace(savedAt: Self.saved, shoppingAt: Self.saved, tab: .family)
        let data = try JSONEncoder().encode(place)
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["tab"] as? String == "family" && Set(json.keys) == ["savedAt", "shoppingAt", "tab"])
        #expect(place.listings == ["The shopping list was open", "On the Family tab"])
    }

    /// One kept before the tab was, or with a tab this build doesn't have, opens over Home as it did.
    @Test func aPlaceWithNoTabStillOpens() throws {
        let data = try JSONEncoder().encode(KeptPlace(savedAt: Self.saved, form: .event(Self.event), tab: .calendar))
        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        for tab in [nil, "garden", 4] as [Any?] {
            json["tab"] = tab
            let back = try JSONDecoder().decode(KeptPlace.self, from: JSONSerialization.data(withJSONObject: json))
            #expect(back.tab == nil && back.form == .event(Self.event) && back.savedAt == Self.saved)
        }
    }

    /// A tab alone is no place, and a question not sent goes back in its box on Home.
    @Test func aTabAloneOpensNothing() {
        let tab = KeptPlace(savedAt: Self.saved, tab: .calendar)
        #expect(tab.isEmpty && !tab.opensAgain && tab.listings.isEmpty)
        #expect(tab.keeping(nil, now: Self.saved) == nil)
        #expect(!KeptPlace(savedAt: Self.saved, askDraft: "When is").opensAgain)
        #expect(Self.place.opensAgain && Self.everything.opensAgain)
    }

    @Test func theNewerTabIsKept() {
        var waiting = Self.place
        waiting.tab = .family
        let form = KeptPlace(savedAt: Self.saved, form: .event(Self.event), tab: .calendar).keeping(waiting, now: Self.saved)
        #expect(form?.tab == .calendar && form?.cleanUp == waiting.cleanUp)
        let list = KeptPlace(savedAt: Self.saved, shoppingAt: Self.saved, tab: .home).keeping(waiting, now: Self.saved)
        #expect(list?.tab == .home)
        // Nothing new leaves it as it was.
        #expect(KeptPlace(savedAt: Self.saved).keeping(waiting, now: Self.saved) == waiting)
    }

    @Test func aPlaceKeptByTheFirstVersionStillOpens() throws {
        // As the first version wrote it: Clean up only, with none of the later parts.
        let data = try JSONEncoder().encode(Self.place)
        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["askDraft"] == nil && json["form"] == nil && json["mealWeek"] == nil)
        json["unknownLaterPart"] = ["x": 1]
        let back = try JSONDecoder().decode(KeptPlace.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(back == Self.place)
    }

    @Test func aPartThisBuildCantReadIsDroppedNotTheRest() throws {
        let data = try JSONEncoder().encode(Self.everything)
        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        // A form a later version added, and a meal week this build can't make sense of.
        json["form"] = ["shoppingTrip": ["_0": ["shop": "Butcher"]]]
        json["mealWeek"] = ["week": 7]
        let back = try JSONDecoder().decode(KeptPlace.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(back.form == nil)
        #expect(back.mealWeek == nil)
        #expect(back.askDraft == Self.everything.askDraft)
        #expect(back.savedAt == Self.saved)
    }

    @Test func typedWordsStayOnThisDevice() {
        var vault = Vault()
        vault.keptPlace = Self.everything
        #expect(vault.forAnotherDevice().keptPlace == nil)
    }

    @Test func aChangeToACalendarEventIsKeptOnlyOnceItDiffers() {
        var opened = Self.event
        opened.existingID = "event-1"
        #expect(!opened.isWorthKeeping(started: opened))
        var changed = opened
        changed.location = "Swimming baths"
        #expect(changed.isWorthKeeping(started: opened))
        // A new event is kept once it says something, and not when the form was only opened.
        #expect(Self.event.isWorthKeeping(started: Self.event))
        var blank = Self.event
        blank.title = " "
        blank.location = ""
        blank.notes = nil
        #expect(!blank.isWorthKeeping(started: blank))

        #expect(!Self.reminder.isWorthKeeping(started: Self.reminder))
        var moved = Self.reminder
        moved.repeats = .fortnightly
        #expect(moved.isWorthKeeping(started: Self.reminder))
    }

    @Test func aWaitingCleanUpIsCarriedOverWithItsOwnDate() {
        let now = Self.saved.addingTimeInterval(2 * 60 * 60)
        let ask = KeptPlace(savedAt: now, askDraft: "Who has swimming")
        let merged = ask.keeping(Self.place, now: now)
        #expect(merged?.askDraft == "Who has swimming")
        #expect(merged?.cleanUp == Self.place.cleanUp)
        // The older date, so the Clean up place still goes a day after it was first kept.
        #expect(merged?.savedAt == Self.saved)

        // A newer Clean up place replaces the waiting one.
        var newer = Self.place
        newer.savedAt = now
        newer.cleanUp?.chosen = ["a"]
        #expect(newer.keeping(Self.place, now: now) == newer)

        // Nothing new keeps what was waiting; nothing at all keeps nothing.
        #expect(KeptPlace(savedAt: now).keeping(Self.place, now: now) == Self.place)
        #expect(KeptPlace(savedAt: now).keeping(nil, now: now) == nil)

        // One over a day old is not carried over.
        let later = Self.saved.addingTimeInterval(25 * 60 * 60)
        let draft = KeptPlace(savedAt: later, askDraft: "When is")
        #expect(draft.keeping(Self.place, now: later) == draft)
    }

    @Test func eachPartIsListed() throws {
        #expect(Self.everything.listings == [
            "A question not sent yet: \u{201C}What's on at the weekend for\u{201D}",
            "A new event, \u{201C}Swimming for Ella\u{201D}",
            "Meals for the week of 4 January, adding a dish \u{201C}Sausage and mash\u{201D} and a swap",
        ])
        #expect(KeptForm.reminder(Self.reminder).listing == "Changes to a reminder, \u{201C}Put the bins out\u{201D}")
        #expect(KeptForm.recipe(KeptRecipe(recipeID: nil, title: " ", serves: 2, minutes: "", ingredients: "", steps: "",
                                           tags: "")).listing == "A new recipe")
        #expect(MealWeekPlace(week: "2027-01-04", slot: KeptMealSlot(day: "2027-01-06", slot: .lunch)).listing
            == "Meals for the week of 4 January, lunch on 6 January")
        // A long question is cut short, on one line.
        let long = KeptPlace(savedAt: Self.saved, askDraft: String(repeating: "swimming ", count: 20) + "\nand more")
        let line = try #require(long.listings.first)
        #expect(line.hasSuffix("\u{2026}\u{201D}"))
        #expect(!line.contains("\n"))
    }

    @Test func theKeptWeekIsFoundAgainFromToday() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        calendar.firstWeekday = 2
        // Wednesday 6 January 2027.
        let now = try #require(MealDay.date("2027-01-06", calendar: calendar))
        #expect(MealWeekPlace(week: "2027-01-04").offset(from: now, calendar: calendar) == 0)
        #expect(MealWeekPlace(week: "2027-01-14").offset(from: now, calendar: calendar) == 1)
        #expect(MealWeekPlace(week: "2026-12-30").offset(from: now, calendar: calendar) == -1)
        // Across the clocks going forward on 28 March.
        #expect(MealWeekPlace(week: "2027-04-05").offset(from: now, calendar: calendar) == 13)
        #expect(MealWeekPlace(week: "not a day").offset(from: now, calendar: calendar) == nil)
    }

    @Test func aScanFinishedWhileLockedOpensOnlyWithTheVaultsKey() throws {
        let key = KeptScanSeal.newPrivateKey()
        let sealed = try KeptScanSeal.seal(Self.looks, to: key.publicKey)
        #expect(try KeptScanSeal.open(sealed, with: key) == Self.looks)
        #expect(throws: (any Error).self) { try KeptScanSeal.open(sealed, with: KeptScanSeal.newPrivateKey()) }
        var changed = sealed
        changed[changed.count - 1] ^= 1
        #expect(throws: (any Error).self) { try KeptScanSeal.open(changed, with: key) }
        // Not readable as it sits in memory.
        #expect(!String(decoding: sealed, as: UTF8.self).contains("blurry"))
    }
}

/// Capture's drafts across a lock (Michael's decision, 26 Dec 2026). The letter is invented.
@Suite("Kept capture")
struct KeptCaptureTests {
    static let saved = Date(timeIntervalSince1970: 1_798_000_000)

    static let drafts = [
        CaptureDraft(kind: .event, title: "Sports day", start: saved, end: saved, isAllDay: true, person: "Ella",
                     line: "Sports day on Wednesday 9 June", link: "https://example.com/sports"),
        CaptureDraft(kind: .reminder, title: "Return the forms", start: saved, end: saved, isAllDay: true,
                     line: "Return the forms by 5 March")
    ]

    @Test func keptInTheVaultAndReadBack() throws {
        var vault = Vault()
        let capture = try #require(KeptCapture.keeping(Self.drafts, formDraftID: Self.drafts[0].id))
        vault.keptPlace = KeptPlace(savedAt: Self.saved, capture: capture)
        let back = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(back.keptPlace?.capture == capture)
        #expect(back.keptPlace?.capture?.formDraftID == Self.drafts[0].id)
        #expect(back.keptPlace?.isEmpty == false)
    }

    @Test func nothingToKeepIsNil() {
        #expect(KeptCapture.keeping([]) == nil)
        // A form id that isn't on the list is dropped.
        #expect(KeptCapture.keeping(Self.drafts, formDraftID: "gone")?.formDraftID == nil)
    }

    @Test func aDraftFromALineWithACodeIsNeverKept() {
        let code = CaptureDraft(kind: .event, title: "Parcel", start: Self.saved, end: Self.saved, isAllDay: true,
                                line: "Your code for Saturday 14 March is 4821")
        #expect(KeptCapture.keeping([code]) == nil)
        #expect(KeptCapture.keeping(Self.drafts + [code])?.drafts == Self.drafts)
    }

    @Test func listedInWhatInglenookKnows() {
        let place = KeptPlace(savedAt: Self.saved, capture: KeptCapture(drafts: Self.drafts))
        #expect(place.listing == "Capture, 2 things found and not added yet: \u{201C}Sports day\u{201D} and 1 more")
        #expect(KeptCapture(drafts: [Self.drafts[1]]).listing
                == "Capture, 1 thing found and not added yet: \u{201C}Return the forms\u{201D}")
    }

    @Test func aDraftOpensTheFormFilledIn() {
        let form = Self.drafts[0].eventDraft
        #expect(form.title == "Sports day")
        #expect(form.isAllDay)
        #expect(form.person == "Ella")
        #expect(form.notes == "https://example.com/sports")
    }
}
