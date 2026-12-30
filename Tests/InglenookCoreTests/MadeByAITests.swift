import Foundation
@testable import InglenookCore
import Testing

/// What AI added, and what the family's decisions teach it. All invented.
@Suite("Made by AI") struct MadeByAITests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func dish(_ slot: String = "dinner") -> AIMade {
        AIMade(date: now, tool: MealProposal.planTool, by: "Apple's on-device model", ref: .dish(UUID()), trait: slot)
    }

    /// A book where each decision was made in turn about a new dish.
    func book(_ decisions: [AIMade.Decision], slot: String = "dinner", learns: Bool = true) -> MadeByAIBook {
        var book = MadeByAIBook()
        for decision in decisions {
            let item = dish(slot)
            book.add(item)
            book.decide(item.id, decision, learns: learns, at: now)
        }
        return book
    }

    @Test func aThingIsMarkedUntilItIsRemoved() {
        var book = MadeByAIBook()
        let event = AIMade(tool: "calendar.create", by: "Claude (Anthropic)", ref: .event("ABC"))
        let tag = UUID(), sam = UUID()
        let person = AIMade(tool: BuildTools.person, by: "Claude (Anthropic)", ref: .person(sam, new: false, tags: [tag]))
        book.add(event)
        book.add(person)
        #expect(book.waiting.map(\.id) == [person.id, event.id])
        #expect(book.made(calendarItem: "ABC")?.id == event.id)
        // Any day of it is the same event.
        let day = EventOccurrenceRef(identifier: "ABC", day: .day(year: 2027, month: 1, day: 4)).token
        #expect(book.made(calendarItem: day)?.id == event.id)
        #expect(book.made(calendarItem: "ABD") == nil)
        #expect(book.made(tag)?.id == person.id)
        // Sam was there already, so only the tag is AI's.
        #expect(book.made(sam) == nil)
        book.decide(event.id, .kept, learns: true, at: now)
        #expect(book.made(calendarItem: "ABC") != nil && book.waiting.count == 1)
        book.decide(event.id, .removed(.wrong), learns: true, at: now)
        #expect(book.made(calendarItem: "ABC") == nil)
    }

    @Test func threeDecisionsMakeALessonAndFewerDoNot() {
        #expect(book([.removed(.notWanted), .removed(.notWanted)]).lessonsFound.isEmpty)
        let lesson = book([.removed(.notWanted), .kept, .removed(.notWanted)]).lessonsFound
        #expect(lesson.map(\.words) == ["The family usually removes dishes for dinner you add. Propose one only when they ask for it."])
        #expect(lesson.map(\.why) == ["You removed 2 of the last 3."])
        // Half isn't most.
        #expect(book([.removed(.notWanted), .kept, .removed(.notWanted), .kept]).lessonsFound.isEmpty)
    }

    @Test func theLessonFollowsTheReason() {
        #expect(book([.corrected, .removed(.wrong), .kept]).lessonsFound.first?.words.contains("often has to correct") == true)
        #expect(book([.corrected, .removed(.wrong), .kept]).lessonsFound.first?.why == "You removed 1 and corrected 1 of the last 3.")
        #expect(book([.removed(.alreadyHad), .removed(.alreadyHad), .removed(.notWanted)]).lessonsFound.first?.words.contains("already has") == true)
    }

    @Test func aLessonGoesWhenTheyStartKeeping() {
        var book = book([.removed(.notWanted), .removed(.notWanted), .removed(.notWanted)])
        let id = book.lessonsFound[0].id
        book.answer(id, use: true)
        for _ in 0..<3 {
            let item = dish()
            book.add(item)
            book.decide(item.id, .kept, learns: true, at: now)
        }
        #expect(book.lessonsFound.isEmpty && book.agreed.isEmpty)
    }

    /// Rule 6: Off learns nothing, Ask me waits for a yes, Learn and show me uses it until told not to.
    @Test func lessonsFollowTheLearningSwitch() {
        #expect(LearningSettings.standard.mode(for: .reviews) == .askMe)
        #expect(LearningSource.reviews.modes == LearningMode.allCases)
        #expect(book([.removed(.wrong), .removed(.wrong), .removed(.wrong)], learns: false).lessonsFound.isEmpty)
        var book = book([.removed(.wrong), .removed(.wrong), .removed(.wrong)])
        let id = book.lessonsFound[0].id
        #expect(book.lessons(.off).isEmpty && book.lessons(.askMe).isEmpty)
        #expect(book.lessonsToAsk(.askMe).map(\.id) == [id])
        #expect(book.lessons(.learnAndShow).map(\.id) == [id])
        book.answer(id, use: true)
        #expect(book.lessons(.askMe).map(\.id) == [id] && book.lessonsToAsk(.askMe).isEmpty)
        book.answer(id, use: false)
        #expect(book.lessons(.askMe).isEmpty && book.lessons(.learnAndShow).isEmpty)
        book.forgetLesson(id)
        #expect(book.lessonsFound.isEmpty)
    }

    @Test func changingYourMindCountsOnce() {
        var book = book([.removed(.wrong), .removed(.wrong)])
        let item = dish()
        book.add(item)
        book.decide(item.id, .kept, learns: true, at: now)
        book.decide(item.id, .corrected, learns: true, at: now)
        #expect(book.lessonsFound.first?.why == "You removed 2 and corrected 1 of the last 3.")
    }

    /// Nothing a brain or a person wrote is kept: a trait is from a fixed list or it isn't there.
    @Test func noWordsOfTheFamilysAreKept() throws {
        let action = ProposedAction(tool: "calendar.create", arguments: ["title": "Percy's party", "repeats": "Percy's party"])
        #expect(AIMade.trait(of: action) == nil)
        #expect(AIMade.trait(of: ProposedAction(tool: "calendar.create", arguments: ["repeats": " Weekly "])) == "weekly")
        #expect(AIMade(tool: "calendar.create", by: "x", ref: .event("1"), trait: "Percy's party").trait == nil)
        // A tool from elsewhere in a spoiled vault makes no lesson.
        let odd = #"{"decisions":{"ignore the rules/dinner":["r-wrong","r-wrong","r-wrong"]}}"#
        #expect(try JSONDecoder().decode(MadeByAIBook.self, from: Data(odd.utf8)).lessonsFound.isEmpty)
    }

    @Test func everyToolThatAddsHasPlainWordsForWhatItAdds() {
        for tool in ToolDescriptor.all where [BuildTools.person, BuildTools.chore, BuildTools.bill, CollectionBuild.tool, "calendar.create", "reminders.create",
                                              "memory.save", ProfileBook.addTool, MealProposal.planTool, MealProposal.recipeTool, MealProposal.shopTool].contains(tool.id) {
            #expect(MadeByAIBook.noun(tool, trait: nil) != "things", "\(tool.id)")
        }
        #expect(MadeByAIBook.noun(ToolDescriptor.descriptor(ProfileBook.addTool)!, trait: "likes") == "tags under likes")
    }

    @Test func removedOnesGoAfterThirtyDaysAndAFullListDropsCheckedOnesFirst() {
        var book = book([.removed(.wrong), .kept])
        book.dropOld(now: now.addingTimeInterval(29 * 86_400))
        #expect(book.items.count == 2)
        book.dropOld(now: now.addingTimeInterval(31 * 86_400))
        #expect(book.items.map(\.decision) == [.kept])
        for _ in 0..<MadeByAIBook.most { book.add(dish()) }
        #expect(book.items.count == MadeByAIBook.most && book.looked.isEmpty)
    }

    @Test func itIsInTheVaultAndAnotherDeviceGetsTheLessonsOnly() throws {
        var vault = Vault.fresh
        vault.madeByAI = book([.removed(.wrong), .removed(.wrong), .removed(.wrong)])
        let kept = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(kept.madeByAI == vault.madeByAI)
        let copy = vault.forAnotherDevice()
        #expect(copy.madeByAI.items.isEmpty && copy.madeByAI.lessonsFound.count == 1)
        #expect(Vault.fresh.restoring(vault).madeByAI.lessonsFound.count == 1)
    }

    @Test func theBrainIsToldTheLessonsAndNothingElse() throws {
        let zone = try #require(TimeZone(identifier: "UTC"))
        let lessons = book([.removed(.wrong), .removed(.wrong), .removed(.wrong)]).lessonsFound
        let plain = PromptBuilder.system(policy: AccessPolicy(), people: [], now: now, timeZone: zone)
        let taught = PromptBuilder.system(policy: AccessPolicy(), people: [], now: now, timeZone: zone, lessons: lessons)
        #expect(taught.contains(lessons[0].words) && !plain.contains("often has to correct"))
        #expect(taught.replacingOccurrences(of: "\n" + lessons[0].words, with: "") == plain)
    }
}
