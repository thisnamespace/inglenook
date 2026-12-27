import Foundation
@testable import InglenookCore
import Testing

/// "Ask AI to build it" for a person. The family is invented.
@Suite("Ask AI to build a person") struct PersonBuildTests {
    static let now = Date(timeIntervalSince1970: 1_798_329_600) // 27 Dec 2026
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    let robin = FamilyProfile(name: "Robin", stage: .adult, birthMonth: 3, birthYear: 1988,
                              allergies: [ProfileTag(text: "Penicillin")], likes: [ProfileTag(text: "Cycling")])
    let sam = FamilyProfile(name: "Sam", stage: .child)
    var profiles: ProfileBook { ProfileBook(people: [robin, sam]) }

    func build(_ arguments: [String: String], in book: ProfileBook? = nil) throws -> PersonBuild {
        try PersonBuild(from: arguments, profiles: book ?? profiles, now: Self.now, calendar: Self.calendar)
    }

    @Test func readsEachField() throws {
        let pip = try build(["name": " Pip ", "stage": "Child", "born": "2019-05",
                             "likes": "Dinosaurs\n- drawing\n", "dislikes": "loud places", "food": "vegetarian",
                             "allergies": "peanuts, sesame"])
        #expect(pip.existing == nil && pip.name == "Pip" && pip.stage == .child)
        #expect(pip.birthYear == 2019 && pip.birthMonth == 5)
        #expect(pip.tags[.likes] == ["Dinosaurs", "drawing"])
        #expect(pip.tags[.dislikes] == ["loud places"] && pip.tags[.food] == ["vegetarian"])
        #expect(pip.tags[.allergies] == ["peanuts", "sesame"])
    }

    @Test func aWholeDateKeepsOnlyTheMonthAndABadOneIsLeftOut() throws {
        #expect(try build(["name": "Pip", "stage": "child", "born": "2019-05-14"]).birthMonth == 5)
        #expect(try build(["name": "Pip", "stage": "child", "born": "2019"]).birthMonth == nil)
        for born in ["May 2019", "2019-13", "1850-01", "2027-06", "soon"] {
            #expect(try build(["name": "Pip", "stage": "child", "born": born]).birthYear == nil, "\(born)")
        }
    }

    @Test func foldsAndCapsTags() throws {
        let likes = (1...30).map { "Thing \($0)" } + ["thing 1", "THING 2"]
        let pip = try build(["name": "Pip", "stage": "child", "likes": likes.joined(separator: "\n"),
                             "food": "Vegetarian\nvégétarian"])
        #expect(pip.tags[.likes]?.count == FamilyProfile.maxTagsPerField)
        #expect(pip.tags[.food] == ["Vegetarian"])
        let long = try build(["name": "Pip", "stage": "child", "likes": String(repeating: "a", count: 90)])
        #expect(long.tags[.likes]?.first?.count == ProfileTag.maxLength)
    }

    @Test func eachProblem() throws {
        #expect(throws: PersonBuild.Problem.noName) { try build(["name": "  ", "stage": "child"]) }
        #expect(throws: PersonBuild.Problem.noName) { try build(["name": "Child C", "stage": "child"]) }
        #expect(throws: PersonBuild.Problem.badStage("")) { try build(["name": "Pip"]) }
        #expect(throws: PersonBuild.Problem.badStage("toddler")) { try build(["name": "Pip", "stage": "toddler"]) }
        #expect(throws: PersonBuild.Problem.nothing) { try build(["name": "Robin", "likes": "cycling"]) }
        let full = ProfileBook(people: (1...ProfileBook.maxProfiles).map { FamilyProfile(name: "Person \($0)") })
        #expect(throws: PersonBuild.Problem.full) { try build(["name": "Pip", "stage": "child"], in: full) }
        for problem in [PersonBuild.Problem.noName, .full, .badStage(""), .badStage("toddler"), .nothing] {
            #expect(!problem.reason.isEmpty)
        }
    }

    /// A cloud brain at Ages and interests knows Robin only as "Adult A".
    @Test func aLabelAddsToThePersonItStandsFor() throws {
        let label = try #require(profiles.labels.label(for: robin.id))
        let more = try build(["name": label, "likes": "swimming"])
        #expect(more.existing?.id == robin.id && more.name == "Robin")
        #expect(more.sentence.hasPrefix("Add to Robin's profile"))
    }

    @Test func keepsWhatIsThereAndUndoPutsItBack() throws {
        var book = profiles
        let original = robin
        let more = try build(["name": "robin", "stage": "child", "born": "1990-01",
                              "likes": "Cycling\nSwimming", "allergies": "penicillin\nlatex"])
        #expect(more.stage == nil && more.birthYear == nil)
        #expect(more.tags[.likes] == ["Swimming"] && more.tags[.allergies] == ["latex"])
        let made = try more.apply(to: &book, now: Self.now)
        let after = try #require(book.profile(original.id))
        #expect(after.name == "Robin" && after.stage == .adult && after.birthYear == 1988 && after.birthMonth == 3)
        #expect(after.likes.map(\.text) == ["Cycling", "Swimming"])
        #expect(after.allergies.map(\.text) == ["Penicillin", "latex"])
        #expect(after.allergies.allSatisfy { $0.source == nil && !$0.learned })
        #expect(made.id == original.id && made.before == original)
        // Undo, as AppModel does it: the profile as it was.
        if let before = made.before, let index = book.people.firstIndex(where: { $0.id == made.id }) { book.people[index] = before }
        #expect(book.profile(original.id) == original)
    }

    @Test func aNewPersonIsAddedWithTheirOwnWords() throws {
        var book = profiles
        let made = try build(["name": "Pip", "stage": "child", "born": "2019-05", "allergies": "peanuts"]).apply(to: &book, now: Self.now)
        #expect(made.before == nil)
        let pip = try #require(book.profile(made.id))
        #expect(pip.name == "Pip" && pip.stage == .child && pip.birthYear == 2019 && pip.birthMonth == 5)
        #expect(pip.allergies.map(\.text) == ["peanuts"] && pip.allergies.first?.source == nil)
        #expect(book.people.count == 3)
        _ = book.remove(made.id)
        #expect(book.people.map(\.id) == profiles.people.map(\.id))
    }

    @Test func anAllergyClearsNoKnownAllergies() throws {
        var sam = self.sam
        sam.noKnownAllergies = true
        var book = ProfileBook(people: [sam])
        _ = try build(["name": "Sam", "allergies": "eggs"], in: book).apply(to: &book, now: Self.now)
        #expect(book.people.first?.noKnownAllergies == false)
    }

    @Test func fullAtTwentyWhenApplied() throws {
        var book = ProfileBook(people: (1..<ProfileBook.maxProfiles).map { FamilyProfile(name: "Person \($0)") })
        let pip = try build(["name": "Pip", "stage": "child"], in: book)
        try book.addProfile(named: "Robin")
        #expect(throws: PersonBuild.Problem.full) { try pip.apply(to: &book, now: Self.now) }
    }

    @Test func theCardNamesEveryAllergy() throws {
        let allergies = ["peanuts", "sesame", "eggs", "milk", "kiwi", "latex", "wasp stings"]
        let pip = try build(["name": "Pip", "stage": "child", "born": "2019-05", "allergies": allergies.joined(separator: "\n"),
                             "likes": (1...8).map { "Like \($0)" }.joined(separator: "\n")])
        for allergy in allergies { #expect(pip.sentence.contains(allergy)) }
        #expect(pip.sentence.hasPrefix("Add Pip to People: a child, born May 2019"))
        #expect(pip.sentence.contains("and 3 more"))
    }

    @Test func anAllergyIsNeverCutShortOrDroppedWithoutAWord() throws {
        let long = "nuts that grow on trees, but not the ones in the ground".replacingOccurrences(of: ",", with: "")
        #expect(long.count > ProfileTag.maxLength)
        #expect(throws: PersonBuild.Problem.allergy(long)) { try build(["name": "Pip", "stage": "child", "allergies": long]) }
        // More than a profile has room for.
        let many = (1...FamilyProfile.maxTagsPerField + 1).map { "Food \($0)" }
        #expect(throws: PersonBuild.Problem.allergy("Food 21")) {
            try build(["name": "Pip", "stage": "child", "allergies": many.joined(separator: "\n")])
        }
    }

    @Test func noneIsNothingToAddAndNeverSaysThereAreNoAllergies() throws {
        for words in ["None", "none.", "No known allergies", "N/A", "unknown", "no allergies"] {
            let pip = try build(["name": "Pip", "stage": "child", "allergies": words, "likes": "trains"])
            #expect(pip.tags[.allergies] == nil, "\(words)")
            var book = profiles
            let made = try pip.apply(to: &book, now: Self.now)
            #expect(book.profile(made.id)?.noKnownAllergies == false)
        }
        #expect(throws: PersonBuild.Problem.noName) { try build(["name": "[name 1]", "stage": "child"]) }
    }

    /// Michael's default for question 72: a person always waits for a tap, from anyone, whatever the grant.
    @Test func itAlwaysWaitsAndFollowsTheProfilesGrant() throws {
        let action = ProposedAction(tool: BuildTools.person, arguments: ["name": "Pip", "stage": "child"])
        var policy = AccessPolicy()
        #expect(ActionValidator.decide(action, policy: policy, from: .onDeviceBrain) != .needsConfirmation)
        policy.set(Grant(access: .read, cloudVisibility: .summary), for: .profiles)
        guard case .denied = ActionValidator.decide(action, policy: policy, from: .onDeviceBrain) else {
            Issue.record("Read only let a person through")
            return
        }
        policy.set(Grant(access: .readWrite, approvals: [BuildTools.person: .allowAndTell], cloudMayAct: true), for: .profiles)
        for proposer in [Proposer.onDeviceBrain, .cloudBrain, .skill, .macApp, .pastedAnswer] {
            #expect(ActionValidator.decide(action, policy: policy, from: proposer) == .needsConfirmation)
        }
        // Not learning: the learning switch for profiles doesn't decide it.
        #expect(ToolDescriptor.descriptor(BuildTools.person)?.learns == false)
    }
}
