import Foundation
import Testing
@testable import InglenookCore

/// The shield on every request to a brain off the device. Every name, number and place is invented.
@Suite("The shield for cloud brains")
struct CloudShieldTests {
    static let utc = DueTests.utc
    /// 4 January 2027.
    static let now = utc.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 12))!

    static func book() -> ProfileBook {
        var book = ProfileBook.empty
        book.people = [FamilyProfile(name: "Alex"), FamilyProfile(name: "Percy", stage: .child)]
        return book
    }

    static func shield(namesGo: Bool = false, rules: ShieldRules = .standard, home: [String] = ["14 Larch Grove, Leeds LS6 2AB"]) -> CloudShield {
        CloudShield(rules: rules, names: namesGo ? nil : NameMask(profiles: book()), home: home, now: now, calendar: utc)
    }

    func plain(_ question: String, namesGo: Bool = false, rules: ShieldRules = .standard) throws -> CloudShielded {
        try Self.shield(namesGo: namesGo, rules: rules).plainClean(CloudWords(question: question))
    }

    /// The model in these tests points at whatever it is told to.
    static func pointing(at found: [ShieldFinding]) -> @Sendable (String) async throws -> ShieldModelResult {
        { _ in ShieldModelResult(found: found) }
    }

    struct Broken: Error {}

    /// A device set to Japan's calendar says 2027 is year 9, and Thailand's that it is 2570. A birth date goes either way.
    @Test(arguments: [Calendar.Identifier.gregorian, .japanese, .buddhist, .hebrew])
    func aBirthDateIsTakenOutWhateverCalendarTheDeviceKeeps(kept: Calendar.Identifier) throws {
        var calendar = Calendar(identifier: kept)
        calendar.timeZone = Self.utc.timeZone
        let shield = CloudShield(rules: .standard, names: nil, home: [], now: Self.now, calendar: calendar)
        #expect(try shield.plainClean(CloudWords(question: "Is 14 March 2019 a Thursday?")).words.question == "Is [date 1] a Thursday?")
        #expect(try shield.plainClean(CloudWords(question: "Is 14 March 2027 a Sunday?")).words.question == "Is 14 March 2027 a Sunday?")
        #expect(SearchShield.isPast("14/03/2019", now: Self.now, calendar: calendar))
        #expect(!SearchShield.isPast("14/03/2028", now: Self.now, calendar: calendar))
    }

    // MARK: Contact details, whatever the level

    @Test(arguments: [
        ("Remind me to ring 07700 900123 on Friday", "Remind me to ring [phone number 1] on Friday"),
        ("Call +44 113 496 0000, please", "Call [phone number 1], please"),
        ("Email sam.okafor@example.com about the fair", "Email [email address 1] about the fair"),
        ("Is LS6 2AB near a park?", "Is [postcode 1] near a park?"),
        ("Send it to 22 Beech Road by Monday", "Send it to [address 1] by Monday"),
        ("The policy is 1234 5678 9012", "The policy is [account number 1]"),
        ("My NI number is AB 12 34 56 C", "My NI number is [account number 1]"),
    ])
    func contactDetailsBecomeLabels(_ words: String, _ sent: String) throws {
        // On the family's own key at Everything too: no answer needs them.
        for namesGo in [false, true] {
            let clean = try plain(words, namesGo: namesGo)
            #expect(clean.words.question == sent)
            #expect(clean.restoring.unmasking(clean.words.question) == words)
            #expect(clean.note != nil)
        }
    }

    @Test func whatIsNotAContactDetailStays() throws {
        for words in ["Plan dinners from 2027-01-04 to 2027-01-10", "Is the 2026-2027 term calendar out?", "Party on 28 December 2026 at 17:30",
                      "Is it 25 minutes to Leeds on the M6?", "Percy's birthday is on 14 March, what shall we do?", "Is there a flat screen in the hall?",
                      "Tickets for 2 adults and 3 children in row 12", "Suggest for 0E1F2A3B-1234-4567-8901-123456789012"] {
            let clean = try plain(words, namesGo: true)
            #expect(clean.words.question == words)
            #expect(clean.removed.isEmpty)
            #expect(clean.note == nil)
        }
    }

    @Test func aDateOfBirthGoes() throws {
        for (words, sent) in [("Percy was born 14/03/2019", "Percy was born [date 1]"), ("Passport for someone born 3 June 1985", "Passport for someone born [date 1]"),
                              ("The form wants 14 March 2019", "The form wants [date 1]")] {
            #expect(try plain(words, namesGo: true).words.question == sent)
        }
    }

    @Test func aSpokenPhoneNumberIsOne() throws {
        let clean = try plain("ring oh seven seven double oh nine oh oh one two three")
        #expect(clean.words.question == "ring [phone number 1]")
    }

    @Test func theSameNumberTwiceIsOneLabel() throws {
        let clean = try plain("Is 07700 900123 or 07700-900-123 or 07700 900456 Jo's?", namesGo: true)
        #expect(clean.words.question == "Is [phone number 1] or [phone number 1] or [phone number 2] Jo's?")
    }

    @Test func theFamilysOwnStreetGoesAndTheTownStays() throws {
        let clean = try plain("What's on near Larch Grove in Leeds?")
        #expect(clean.words.question == "What's on near [address 1] in Leeds?")
    }

    // MARK: Names, places and health, below Everything

    @Test func namesAreTheProfilesLabels() throws {
        let clean = try plain("Is Percy free after Alex's meeting?")
        #expect(clean.words.question == "Is Child B free after Adult A's meeting?")
        #expect(clean.removed == [.name])
        #expect(clean.restoring.unmasking("Child B is free at 4.") == "Percy is free at 4.")
        // At Everything on the family's own key, names stay.
        #expect(try plain("Is Percy free?", namesGo: true).words.question == "Is Percy free?")
    }

    @Test func aNamedSchoolAndAnEmployerBecomeLabels() throws {
        let clean = try plain("Percy starts at Hillside Primary School and Alex works at Sample Bank")
        #expect(clean.words.question == "Child B starts at [school 1] and Adult A works at [workplace 1]")
        #expect(clean.removed == [.name, .school, .workplace])
        #expect(clean.restoring.unmasking("Email [school 1] first") == "Email Hillside Primary School first")
        // A school's name never goes, even where names do (rule 13).
        #expect(try plain("Percy starts at Hillside Primary School", namesGo: true).words.question == "Percy starts at [school 1]")
    }

    @Test func healthGoesButAnAllergyStays() throws {
        #expect(try plain("When is the asthma review?").words.question == "When is the [health detail 1] review?")
        // An answer about food that wasn't told of an allergy could do harm.
        for words in ["What can I cook with no eggs, for a nut allergy?", "Is this alright for a coeliac?", "An autism friendly cinema"] {
            #expect(try plain(words).words.question == words)
        }
        var rules = ShieldRules.standard
        rules.set(.label, for: .health)
        #expect(try plain("Dinner for a nut allergy", rules: rules).words.question == "Dinner for a [health detail 1]")
    }

    // MARK: The list in Settings

    @Test func theFamilysOwnWordsAreFollowed() throws {
        var rules = ShieldRules.standard
        rules.setWord(ShieldWord(text: "Project Heron"))
        rules.setWord(ShieldWord(text: "Hillside Primary", treatment: .keep))
        rules.setWord(ShieldWord(text: "grumpy", treatment: .remove))
        let clean = try plain("Is the grumpy project heron call before the Hillside Primary fair?", rules: rules)
        #expect(clean.words.question == "Is the [private detail 1] call before the Hillside Primary fair?")
        #expect(clean.restoring.unmasking("Move [private detail 1]") == "Move project heron")
    }

    @Test func contactDetailsCannotBeSetToKeep() throws {
        var rules = ShieldRules.standard
        for kind in ShieldRules.neverKept {
            rules.set(.keep, for: kind)
            #expect(rules.chosen(kind) == nil)
        }
        rules.set(.remove, for: .phone)
        #expect(try plain("Ring 07700 900123 today", rules: rules).words.question == "Ring today")
        // Nor by a vault someone has changed: Keep is read as the standard.
        let forced = try JSONDecoder().decode(ShieldRules.self, from: Data(#"{"kinds":{"phone":"keep","school":"keep","club":"later"}}"#.utf8))
        #expect(forced.treatment(for: .phone, namesGo: true) == .label)
        #expect(forced.treatment(for: .school, namesGo: true) == .label)
        #expect(forced.treatment(for: .club, namesGo: false) == .label)
        #expect(forced.checksWithModel)
    }

    @Test func aSetOfRulesComesBackAsItWas() throws {
        var rules = ShieldRules.standard
        rules.set(.remove, for: .club)
        rules.setWord(ShieldWord(text: "Larch"))
        rules.setWord(ShieldWord(text: "larch", treatment: .remove))
        rules.setWord(ShieldWord(text: " "))
        #expect(rules.words.map(\.treatment) == [.remove])
        #expect(try JSONDecoder().decode(ShieldRules.self, from: JSONEncoder().encode(rules)) == rules)
        #expect(Vault.fresh.shield == .standard)
    }

    // MARK: The context and the earlier turns

    @Test func theWholeRequestIsCleanedTogether() throws {
        let words = CloudWords(
            question: "Who is 07700 900123?",
            items: [ContextItem(id: "0E1F-12345678", source: .calendar, title: "Lunch with Alex, 07700 900123", when: "Mon 4 Jan 2027 12:00",
                                detail: "Ring 0113 496 0000 at 22 Beech Road"),
                    ContextItem(id: "P1", source: .profiles, title: "Child B, 9", detail: "Allergies: nuts. Access: asthma")],
            history: [ConversationTurn(role: .user, text: "Add Percy's swimming"), ConversationTurn(role: .assistant, text: "Percy swims on Tuesday")])
        let clean = try Self.shield().plainClean(words)
        #expect(clean.words.question == "Who is [phone number 1]?")
        #expect(clean.words.items[0].title == "Lunch with Adult A, [phone number 1]")
        #expect(clean.words.items[0].detail == "Ring [phone number 2] at [address 1]")
        // Inglenook's own id and time are never touched, nor what a profile shares on purpose.
        #expect(clean.words.items[0].id == words.items[0].id && clean.words.items[0].when == words.items[0].when)
        #expect(clean.words.items[1] == words.items[1])
        #expect(clean.words.history.map(\.text) == ["Add Child B's swimming", "Child B swims on Tuesday"])
    }

    /// Whatever goes in, nothing plain code knows is left in what comes out.
    @Test func theLastCheckHoldsForEveryItem() throws {
        let titles = ["Ring 07700 900123", "Dentist LS6 2AB", "Percy at Hillside Primary School", "sam@example.com", "Card 4000 1234 5678 9010"]
        let shield = Self.shield()
        let clean = try shield.plainClean(CloudWords(question: "What's on?", items: titles.enumerated().map {
            ContextItem(id: "\($0.offset)", source: .calendar, title: $0.element)
        }))
        for item in clean.words.items { #expect(shield.check(item.title).isEmpty) }
        let sent = clean.words.items.map(\.title).joined(separator: "\n")
        for secret in ["07700", "LS6", "Percy", "Hillside", "example.com", "4000"] { #expect(!sent.contains(secret)) }
    }

    // MARK: Nothing goes when a step fails

    @Test func aSecurityCodeIsTakenOutAndTheRestGoes() throws {
        let asked = try plain("My verification code is 482913, what is it for?")
        #expect(asked.words.question == "My verification code is (taken out), what is it for?")
        #expect(asked.removed == [.secret] && !asked.labels.values.contains("482913"))
        #expect(throws: CloudShieldStop.securityCode) { try plain("My verification code is 482913") }
        let clean = try Self.shield().plainClean(CloudWords(question: "What's on?", items: [
            ContextItem(id: "1", source: .reminders, title: "Your login code is 482913"),
            ContextItem(id: "2", source: .reminders, title: "Milk", detail: "Semi-skimmed\nYour security code is 482913")]))
        #expect(clean.words.items.map(\.title) == ["Milk"])
        #expect(clean.words.items[0].detail == "Semi-skimmed")
    }

    @Test func withoutTheModelNothingGoes() async throws {
        let words = CloudWords(question: "Is Percy free?")
        await #expect(throws: CloudShieldStop.modelUnavailable) { try await Self.shield().clean(words, model: nil) }
        await #expect(throws: CloudShieldStop.modelFailed) { try await Self.shield().clean(words, model: { _ in throw Broken() }) }
        // Switched off by the family, plain code is enough.
        var rules = ShieldRules.standard
        rules.checksWithModel = false
        let clean = try await Self.shield(rules: rules).clean(words, model: nil)
        #expect(clean.words.question == "Is Child B free?")
        for stop in [CloudShieldStop.securityCode, .modelUnavailable, .modelFailed, .stillFound([.phone])] {
            #expect(stop.localizedDescription.contains("nothing was sent"))
        }
    }

    // MARK: What the model points at

    @Test func whatTheModelFindsBecomesALabel() async throws {
        let words = CloudWords(question: "Is Zoë's mum Priya coming with Percy?", items: [ContextItem(id: "1", source: .calendar, title: "Lunch with Priya")])
        let clean = try await Self.shield().clean(words, model: Self.pointing(at: [
            ShieldFinding("Priya", .otherName), ShieldFinding("Zoe", .otherName), ShieldFinding("Child B", .otherName),
            ShieldFinding("someone", .otherName), ShieldFinding("not in the text", .school)]))
        #expect(clean.words.question == "Is [person 2]'s mum [person 1] coming with Child B?")
        #expect(clean.words.items[0].title == "Lunch with [person 1]")
        #expect(clean.restoring.unmasking("Ask [person 1] about Child B") == "Ask Priya about Percy")
        #expect(clean.removed == [.name, .otherName])
    }

    @Test func theModelNeverSeesWhatPlainCodeTookOut() async throws {
        let seen = Seen()
        _ = try await Self.shield().clean(CloudWords(question: "Ring Percy on 07700 900123")) { text in
            await seen.keep(text)
            return ShieldModelResult(found: [])
        }
        let text = await seen.text
        #expect(text == "Ring Child B on [phone number 1]")
    }

    @Test func aLongTextIsReadInPartsAndNoneIsSkipped() async throws {
        let long = String(repeating: "We went to the park and had lunch. ", count: 120) + "Priya came."
        #expect(CloudShield.parts(of: long).count == 3)
        #expect(CloudShield.parts(of: long).allSatisfy { $0.count <= CloudShield.partLength })
        // The name is in the last part.
        let clean = try await Self.shield().clean(CloudWords(question: long)) { text in
            ShieldModelResult(found: text.contains("Priya") ? [ShieldFinding("Priya", .otherName)] : [])
        }
        #expect(clean.words.question.hasSuffix("[person 1] came."))
        let tooLong = String(repeating: "word ", count: 6_000)
        await #expect(throws: CloudShieldStop.tooLong) { try await Self.shield().clean(CloudWords(question: tooLong), model: Self.pointing(at: [])) }
    }

    actor Seen {
        var text = ""
        func keep(_ words: String) { text = words }
    }

    /// At Everything on the family's own key, what the model points at stays: that level says it may.
    @Test func atEverythingOnlyContactDetailsGo() async throws {
        let clean = try await Self.shield(namesGo: true).clean(CloudWords(question: "Does Priya have 07700 900123?"),
                                                               model: Self.pointing(at: [ShieldFinding("Priya", .otherName)]))
        #expect(clean.words.question == "Does Priya have [phone number 1]?")
    }

    /// An answer's action has the real words back, so a reminder to ring someone holds the number.
    @Test func anActionGetsTheRealWordsBack() throws {
        let clean = try plain("Remind me to ring 07700 900123 about Percy")
        let reply = BrainReply(reply: "I'll add it for [phone number 1].", actions: [
            ProposedAction(tool: "reminders.create", arguments: ["title": "Ring [phone number 1] about Child B"])])
        let back = reply.unmasking(clean.restoring)
        #expect(back.reply == "I'll add it for 07700 900123.")
        #expect(back.actions.first?.arguments["title"] == "Ring 07700 900123 about Percy")
    }
}

/// Whether a brain off the device learns the town the family lives in (Michael, 30 Dec 2026). The home area is
/// part of Profiles, so it goes at the level chosen for Profiles and by no other way. The town is invented.
@Suite("The family's own town and cloud brains")
struct HomeTownShieldTests {
    static func vault(profiles: CloudVisibility = .none, calendar: CloudVisibility = .full) -> Vault {
        var vault = Vault.fresh
        vault.profiles.homeArea = "Thornbury"
        vault.policy.set(Grant(access: .read, cloudVisibility: calendar), for: .calendar)
        vault.policy.set(Grant(access: .read, cloudVisibility: profiles), for: .profiles)
        return vault
    }

    static let event = FamilyEvent(id: "E1", title: "Thornbury carol concert", start: CloudShieldTests.now, end: CloudShieldTests.now.addingTimeInterval(3600),
                                   calendarID: "family", location: "Town Hall, Thornbury")

    /// What a cloud brain is sent of that event, with the question.
    static func sent(_ vault: Vault, question: String = "What's on this week?", typed: Bool = true, to kind: BrainKind = .claude) throws -> CloudWords {
        let items = ContextGate.filter([event.contextItem(calendar: CloudShieldTests.utc)], policy: vault.policy, brain: kind)
        let shield = try #require(vault.cloudShield(for: kind, now: CloudShieldTests.now, calendar: CloudShieldTests.utc))
        return try shield.plainClean(CloudWords(question: question, items: items, history: [ConversationTurn(role: .assistant, text: "It's mild in Thornbury.")],
                                                questionTyped: typed)).words
    }

    static func all(_ words: CloudWords) -> String {
        var texts = [words.question]
        for item in words.items { texts += [item.title, item.detail ?? ""] }
        for turn in words.history { texts.append(turn.text) }
        return texts.joined(separator: "\n")
    }

    @Test func withProfilesAtNothingNoEventSaysWhereHomeIs() throws {
        for kind in [BrainKind.claude, .ollama, .privateCloud] {
            let text = Self.all(try Self.sent(Self.vault(), to: kind))
            #expect(!text.contains("Thornbury"), "\(kind)")
        }
        // The rest of the place stays at Everything, and the answer has the town put back here.
        let shield = try #require(Self.vault().cloudShield(for: .claude, now: CloudShieldTests.now, calendar: CloudShieldTests.utc))
        let clean = try shield.plainClean(CloudWords(question: "Where is it?", items: [Self.event.contextItem(calendar: CloudShieldTests.utc)]))
        #expect(clean.words.items.first?.title == "[address 1] carol concert")
        #expect(clean.words.items.first?.detail == "Town Hall, [address 1]")
        #expect(clean.restoring.unmasking("It's in [address 1].") == "It's in Thornbury.")
        #expect(clean.removed == [.address])
    }

    /// At Titles and times the place is never sent, and a title that names the town is held back the same way.
    @Test func atTitlesAndTimesThePlaceNeverGoes() throws {
        let words = try Self.sent(Self.vault(calendar: .summary))
        #expect(words.items.first?.detail == nil)
        #expect(!Self.all(words).contains("Thornbury"))
    }

    /// At Ages and interests the home area is shared on purpose, as Settings says.
    @Test func withTheHomeAreaSharedItStays() throws {
        let text = Self.all(try Self.sent(Self.vault(profiles: .summary)))
        #expect(text.contains("Town Hall, Thornbury"))
    }

    /// Asked about by name just now, it is the user's own to say, and a label couldn't be answered about.
    @Test func theTownYouTypeGoesAsWritten() throws {
        let words = try Self.sent(Self.vault(), question: "What's on in Thornbury?")
        #expect(words.question == "What's on in Thornbury?" && words.items.first?.title == "Thornbury carol concert")
        // Words from a Shortcut aren't typed.
        let handed = Self.all(try Self.sent(Self.vault(), question: "What's on in Thornbury?", typed: false))
        #expect(!handed.contains("Thornbury"))
    }

    /// The Claude app and AI apps on the Mac go by the same level. A shop's name keeps its town where only a
    /// name is sent, or a place on a statement couldn't be sorted.
    @Test func appsGoByTheSameLevel() throws {
        let words = CloudWords(question: "", items: [Self.event.contextItem(calendar: CloudShieldTests.utc)])
        let shown = try Self.vault().appShield(showsSources: true, now: CloudShieldTests.now, calendar: CloudShieldTests.utc).plainClean(words)
        #expect(!Self.all(shown.words).contains("Thornbury"))
        #expect(Self.vault().appShield(now: CloudShieldTests.now, calendar: CloudShieldTests.utc).leavesAlone("Thornbury Bakery"))
        // An everyday word that is also a town stays a word.
        var reading = Self.vault()
        reading.profiles.homeArea = "Reading"
        let shield = try #require(reading.cloudShield(for: .claude, now: CloudShieldTests.now, calendar: CloudShieldTests.utc))
        let ideas = try shield.plainClean(CloudWords(question: "Any reading ideas?", questionTyped: false))
        #expect(ideas.words.question == "Any reading ideas?")
    }

    /// The instructions every question goes with name no place.
    @Test func theInstructionsNameNoPlace() {
        let words = PromptBuilder.system(policy: Self.vault(profiles: .full).policy, people: ["Ella"], now: CloudShieldTests.now, timeZone: CloudShieldTests.utc.timeZone)
        #expect(!words.contains("Thornbury"))
    }
}
