import Foundation
@testable import InglenookCore
import Testing

/// "Ask AI to build it". The family and what they collect are invented.
@Suite("Ask AI to build it") struct CollectionBuildTests {
    let ella = FamilyProfile(name: "Ella", stage: .child)
    var profiles: ProfileBook { ProfileBook(people: [FamilyProfile(name: "Sam"), ella]) }

    func build(_ arguments: [String: String]) throws -> CollectionBuild {
        try CollectionBuild(from: ["name": "Brickworld Botanical", "person": "Ella"].merging(arguments) { $1 }, profiles: profiles)
    }

    @Test func aDraftIsReadIntoHasWantsAndNeeds() throws {
        let draft = try build(["text": "- Orchid (10311)\n- Sunflowers", "wants": "Bonsai", "needs": "1. Tulips\n2. Orchid\n3. Roses\n\n"])
        #expect(draft.has == ["Orchid", "Sunflowers"])
        #expect(draft.wants == ["Bonsai"])
        // The orchid is had already, and no product code is taken from a brain.
        #expect(draft.needs == ["Tulips", "Roses"])
        #expect(draft.sentence == "Build Ella's collection: Brickworld Botanical. Has Orchid and Sunflowers. Wants Bonsai. "
                + "Still needs Tulips and Roses. The AI wrote that list from memory, so check it")
    }

    @Test func oneLineOfCommasIsSeveralThings() throws {
        #expect(try build(["text": "Orchid, Sunflowers, Bonsai"]).has == ["Orchid", "Sunflowers", "Bonsai"])
    }

    /// What was switched off on the list isn't added, and what is left reads back as it was.
    @Test func thingsSwitchedOffAreLeftOut() throws {
        let arguments = ["name": "Brickworld Botanical", "person": "Ella", "text": "Orchid\nFern, small", "wants": "Bonsai", "needs": "Tulips\nRoses"]
        let draft = try CollectionBuild(from: arguments, profiles: profiles)
        #expect(draft.all == ["Orchid", "Fern, small", "Bonsai", "Tulips", "Roses"])
        let kept = try CollectionBuild(from: draft.arguments(leavingOut: ["Orchid", "Bonsai", "Roses"], from: arguments), profiles: profiles)
        #expect(kept.has == ["Fern, small"])
        #expect(kept.wants.isEmpty)
        #expect(kept.needs == ["Tulips"])
        #expect(kept.name == draft.name)
    }

    @Test func onlyDraftsThatAddMayBeAddedTogether() {
        func action(_ tool: String) -> ProposedAction { ProposedAction(tool: tool, arguments: [:]) }
        #expect(AddTogether.allows([action(BuildTools.chore), action(BuildTools.chore)]))
        #expect(AddTogether.allows([action(MealProposal.planTool), action(MealProposal.recipeTool)]))
        #expect(!AddTogether.allows([action(BuildTools.chore)]))
        for tool in ["calendar.delete", "reminders.delete", "checkins.change", "messages.send"] {
            #expect(!AddTogether.allows([action(BuildTools.chore), action(tool)]))
        }
    }

    /// Names put right on the collection's own page change the name and nothing else.
    @Test func aNameIsPutRightWhereItIs() throws {
        var book = CollectionBook()
        var orchid = CollectionItem(name: "Orkid", state: .have, bought: BoughtMark(on: Date(timeIntervalSince1970: 0)))
        orchid.note = "From Gran"
        let old = ItemCollection(name: "Brickworld Botanical", owner: "Ella", profileID: ella.id,
                                 items: [orchid, CollectionItem(name: "Bonsai", state: .want), CollectionItem(name: "Rose", state: .missing)])
        book.add(old)
        let draft = try build(["fixes": "Orkid => Orchid\nBonsai \u{2192} Bonsai Tree\nNot there => Tulips\nRose => Orchid\nplain words", "needs": "Orchid\nSunflowers"])
        #expect(draft.fixes.map(\.words) == ["Orkid to Orchid", "Bonsai to Bonsai Tree", "Not there to Tulips", "Rose to Orchid"])
        // What it puts right isn't added as well.
        #expect(draft.needs == ["Sunflowers"])
        _ = try draft.apply(to: &book)
        let items = book.collections[0].items
        #expect(items.map(\.name) == ["Orchid", "Bonsai Tree", "Rose", "Sunflowers"])
        #expect(items[0].id == orchid.id && items[0].note == "From Gran" && items[0].bought != nil && items[0].state == .have)
        // One switched off is left as it is.
        let kept = try CollectionBuild(from: draft.arguments(leavingOut: ["Orkid to Orchid"], from: ["name": "Brickworld Botanical", "person": "Ella"]), profiles: profiles)
        #expect(!kept.fixes.map(\.was).contains("Orkid") && kept.fixes.count == 3)
        // Only corrections, and nothing they name is there: no empty collection is made.
        var none = CollectionBook()
        #expect(throws: CollectionBuild.Problem.nothing) { try build(["fixes": "Orkid => Orchid"]).apply(to: &none) }
    }

    /// Fix needs no words, and shows a brain the names and numbers and nothing else.
    @Test func fixGivesNamesAndNumbersAndNothingElse() throws {
        var orchid = CollectionItem(name: "Orkid", code: ProductCode("10311"), pricePence: 4299, state: .have, bought: BoughtMark(on: Date(timeIntervalSince1970: 0)))
        orchid.note = "From Gran"
        var collection = ItemCollection(name: "Brickworld Botanical", owner: "Ella", profileID: ella.id, items: [orchid, CollectionItem(name: "Bonsai", state: .want)])
        let prompt = CollectionBuild.fixPrompt(collection)
        #expect(prompt.contains("Orkid (10311)\nBonsai") && prompt.contains("Brickworld Botanical") && prompt.contains(CollectionBuild.tool))
        #expect(!prompt.contains("42") && !prompt.contains("Gran") && !prompt.lowercased().contains("bought"))
        // A number copied back with the name still finds it.
        var book = CollectionBook()
        book.add(collection)
        _ = try build(["fixes": "Orkid (10311) => Orchid"]).apply(to: &book)
        #expect(book.collections[0].items[0].name == "Orchid")
        // An empty one is filled in from its name alone.
        collection.items = []
        #expect(CollectionBuild.fixPrompt(collection).hasPrefix("Fill in Ella's collection called Brickworld Botanical"))
        // A long one is cut, and says so.
        let many = try #require(CollectionBuild.shown((1...2000).map { CollectionItem(name: "Card number \($0)") }))
        #expect(many.count < CollectionBuild.mostShown + 60 && many.contains("more that aren't listed"))
        #expect(CollectionBuild.shown([]) == nil)
    }

    /// Putting a name right writes over what is there, so it waits whatever the grant says (rule 4).
    @Test func aCorrectionAlwaysWaitsForATap() {
        var policy = AccessPolicy()
        var grant = Grant(access: .readWrite)
        grant.approvals = [CollectionBuild.tool: .allowAndTell]
        policy.set(grant, for: .profiles)
        func decide(_ arguments: [String: String]) -> ActionDecision {
            ActionValidator.decide(ProposedAction(tool: CollectionBuild.tool, arguments: arguments), policy: policy, from: .onDeviceBrain)
        }
        #expect(decide(["text": "Orchid"]) == .runAndTell)
        #expect(decide(["fixes": "Orkid => Orchid"]) == .needsConfirmation)
    }

    @Test func aDraftThatCannotBeReadSaysWhy() {
        #expect(throws: CollectionBuild.Problem.nothing) { try build(["text": " \n - \n"]) }
        #expect(throws: CollectionBuild.Problem.noName) { try build(["name": " ", "text": "Orchid"]) }
        #expect(throws: CollectionBuild.Problem.noPerson("Robin")) { try build(["person": "Robin", "text": "Orchid"]) }
    }

    @Test func addingToOneTheyHaveKeepsWhatIsThereAndUndoPutsItBack() throws {
        var book = CollectionBook()
        let bonsai = CollectionItem(name: "Bonsai", state: .have, bought: BoughtMark(on: Date(timeIntervalSince1970: 0)))
        let old = ItemCollection(name: "brickworld botanical", owner: "Ella", profileID: ella.id,
                                 items: [bonsai, CollectionItem(name: "Orchid", state: .missing)])
        book.add(old)
        let made = try build(["text": "Orchid", "wants": "Bonsai", "needs": "Roses"]).apply(to: &book)
        #expect(book.collections.count == 1 && made.id == old.id && made.before == old)
        let items = book.collections[0].items
        #expect(items.map(\.name) == ["Bonsai", "Orchid", "Roses"])
        // The AI can't take something away from what they have.
        #expect(items.map(\.state) == [.have, .have, .missing])
        #expect(items[0].bought != nil)
    }

    @Test func aNewOneBelongsToThePersonAndIsCutToSize() throws {
        var book = CollectionBook()
        let many = (1...400).map { "Card \($0)" }.joined(separator: "\n")
        let made = try build(["needs": many]).apply(to: &book)
        #expect(made.before == nil)
        #expect(book.collections.first?.profileID == ella.id)
        #expect(book.collections.first?.items.count == CollectionBuild.maxItems)
    }

    /// Rule 4: off refuses, on waits for a tap, whoever proposes it from outside.
    @Test func itFollowsTheGrantForProfiles() throws {
        let action = ProposedAction(tool: CollectionBuild.tool, arguments: ["name": "Cards", "person": "Ella", "text": "One"])
        var policy = AccessPolicy()
        policy.set(Grant(access: .read), for: .profiles)
        guard case .denied = ActionValidator.decide(action, policy: policy, from: .onDeviceBrain) else {
            Issue.record("Read only let a collection through")
            return
        }
        policy.set(Grant(access: .readWrite), for: .profiles)
        for proposer in [Proposer.onDeviceBrain, .cloudBrain, .macApp] {
            #expect(ActionValidator.decide(action, policy: policy, from: proposer) == .needsConfirmation)
        }
    }

    @Test func eachScreenAsksForItsOwnAction() throws {
        let words = "Brickworld Botanical, has the orchid"
        let collection = try #require(AskToBuild.collection(owner: "Ella", named: nil).prompt(words))
        #expect(collection.contains(words) && collection.contains(CollectionBuild.tool) && collection.contains("Ella"))
        #expect(try #require(AskToBuild.recipe.prompt("veggie chilli")).contains(MealProposal.recipeTool))
        let week = try #require(AskToBuild.mealWeek(days: ["2027-01-04", "2027-01-10"]).prompt("fish on Friday"))
        #expect(week.contains(MealProposal.planTool) && week.contains("2027-01-10"))
        #expect(AskToBuild.recipe.prompt("  \n") == nil)
        #expect(AskToBuild.mealWeek(days: []).prompt("fish") == nil)
        #expect(try #require(AskToBuild.recipe.prompt(String(repeating: "a", count: 5000))).count < 1000)
    }
}
