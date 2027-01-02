import Foundation
@testable import InglenookCore
import Testing

/// "Add dentist Friday at 9", then "yes" (Michael, 30 Dec 2026): when a yes is as good as the tap, and every time it
/// isn't. Names and dates are invented.
@Suite("A yes to what was asked for") struct SpokenYesTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.locale = Locale(identifier: "en_GB")
        return calendar
    }()
    /// Wednesday 30 December 2026, 10:00.
    static let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 10))!

    static let dentist = ProposedAction(tool: "calendar.create", arguments: ["title": "Dentist", "start": "2027-01-01T09:00", "end": "2027-01-01T10:00"])
    static let gran = ProposedAction(tool: "reminders.create", arguments: ["title": "Ring Gran", "due": "2026-12-31T18:00"])
    static let milk = ProposedAction(tool: MealProposal.shopTool, arguments: ["text": "milk, eggs"])
    static let later = ProposedAction(tool: "calendar.update", arguments: ["eventID": "e1", "start": "2027-01-02T10:00"])

    static func policy(_ access: AccessLevel = .readWrite, approvals: [String: Approval] = [:]) -> AccessPolicy {
        var policy = AccessPolicy()
        for source in [ConnectorID.calendar, .reminders, .meals, .messages, .mail, .invites] { policy.set(Grant(access: access, approvals: approvals), for: source) }
        return policy
    }

    static func change(_ action: ProposedAction, from proposer: Proposer = .onDeviceBrain, title: String? = nil) -> SpokenYes.Change {
        SpokenYes.Change(action: action, proposer: proposer, place: action.tool == MealProposal.shopTool ? nil : "Family", title: title)
    }

    static func room(_ waiting: Int = 1) -> SpokenYes.Room { SpokenYes.Room(isUnlocked: true, waiting: waiting) }

    static func standing(_ changes: [SpokenYes.Change], in room: SpokenYes.Room? = nil, policy: AccessPolicy = policy(),
                         level: SpokenYesLevel = .addAndPlan) -> SpokenYes.Standing {
        SpokenYes.standing(changes, in: room ?? Self.room(changes.count), policy: policy, level: level, now: now, calendar: calendar)
    }

    /// Only the tap does it, and what is said about it says so.
    static func needsTap(_ standing: SpokenYes.Standing, because why: String) -> Bool {
        guard case .tap(let words) = standing else { return false }
        return words.contains(why) && words.hasSuffix("so it needs your tap. The button is on the screen.")
    }

    // MARK: What a yes does

    @Test func whatWasAskedForIsSaidBackInFull() {
        #expect(Self.standing([Self.change(Self.dentist)])
            == .word(.addAsked, question: "I'll add Dentist on Friday 1 January from 09:00 to 10:00, in Family. Shall I?"))
        #expect(Self.standing([Self.change(Self.gran)])
            == .word(.addAsked, question: "I'll add a reminder, Ring Gran, for Thursday 31 December at 18:00, in Family. Shall I?"))
        #expect(Self.standing([Self.change(Self.milk)]) == .word(.addAsked, question: "I'll add milk and eggs to the shopping list. Shall I?"))
        #expect(Self.standing([Self.change(Self.later, title: "Swimming")])
            == .word(.changeAsked, question: "I'll change Swimming, in Family: the start to Saturday 2 January at 10:00. Shall I?"))
    }

    @Test func whatIsDoneAtOnceIsSaidInFullAndADeleteIsAlwaysAskedAbout() throws {
        #expect(SpokenYes.mayBeDoneAtOnce(.addAsked) && SpokenYes.mayBeDoneAtOnce(.changeAsked) && SpokenYes.mayBeDoneAtOnce(.sendAsked))
        for kind in [OfferKind.deleteAsked, .money, .deletes, .leavesDevice, .othersWords, .change] { #expect(!SpokenYes.mayBeDoneAtOnce(kind)) }
        #expect(SpokenYes.made(Self.change(Self.dentist), now: Self.now, calendar: Self.calendar) == "Added Dentist on Friday 1 January from 09:00 to 10:00, in Family.")
        #expect(SpokenYes.made(Self.change(Self.later, title: "Swimming"), now: Self.now, calendar: Self.calendar)
            == "Changed Swimming, in Family: the start to Saturday 2 January at 10:00.")
        #expect(SpokenYes.made(Self.change(ProposedAction(tool: "reminders.complete", arguments: ["reminderID": "r"]), title: "Ring Gran"), now: Self.now, calendar: Self.calendar)
            == "Ticked off Ring Gran, in Family.")
        // These say more once they are done: what was on the list already, or an allergy.
        #expect(SpokenYes.made(Self.change(Self.milk), now: Self.now, calendar: Self.calendar) == nil)
        #expect(SpokenYes.made(Self.dentistGoes(), now: Date(), calendar: .current) == nil)
    }

    @Test(arguments: ["stop", "Stop that", "cancel that", "No, cancel it", "don\u{2019}t do that"])
    func aStopTakesBackWhatWasJustDone(_ said: String) { #expect(UndoWords.stopsIt(said)) }

    @Test(arguments: ["cancel the dentist", "stop the timer", "yes", "make it ten"])
    func otherWordsDoNot(_ said: String) { #expect(!UndoWords.stopsIt(said)) }

    @Test func whoItIsForAndHowItRepeatsAreSaidToo() {
        var action = Self.dentist
        action.arguments["person"] = "Ella"
        action.arguments["repeats"] = "weekly"
        guard case .word(_, let question) = Self.standing([Self.change(action)]) else {
            Issue.record("It wasn't said back")
            return
        }
        #expect(question.contains(", for Ella, in Family, repeating every week"))
        let allDay = ProposedAction(tool: "calendar.create", arguments: ["title": "Bin day", "start": "2027-01-01"])
        #expect(Self.standing([Self.change(allDay)]) == .word(.addAsked, question: "I'll add Bin day on Friday 1 January, all day, in Family. Shall I?"))
    }

    @Test func severalAreEachReadOut() {
        #expect(Self.standing([Self.change(Self.dentist), Self.change(Self.milk)]) == .word(.addAsked, question:
            "That's 2 changes. Add Dentist on Friday 1 January from 09:00 to 10:00, in Family. Add milk and eggs to the shopping list. Shall I?"))
        let six = (0..<6).map { _ in Self.change(Self.dentist) }
        #expect(Self.needsTap(Self.standing(six), because: "more than I can read out"))
    }

    /// A cloud brain's change is made by the person's yes as it is by their tap.
    @Test func aCloudBrainsChangeMayHaveAYesToo() {
        guard case .word = Self.standing([Self.change(Self.dentist, from: .cloudBrain)]) else {
            Issue.record("It needed a tap")
            return
        }
    }

    @Test(arguments: ["yes", "Yes please", "go on", "Add it", "yes, add it", "OK", "do it", "Yes, that's right"])
    func theseAddIt(said: String) {
        #expect(OfferAnswer.read(said, to: SpokenOffer(.addAsked), isOwnWords: true) == .yes([]), "\(said)")
    }

    @Test(arguments: ["no", "No thanks", "leave it", "don\u{2019}t add it", "no, leave it out", "forget it"])
    func theseLeaveItOut(said: String) {
        #expect(OfferAnswer.read(said, to: SpokenOffer(.addAsked), isOwnWords: true) == .no, "\(said)")
    }

    /// Anything more is a new thing said, for plain code or a brain to put right, and adds nothing.
    @Test(arguments: ["make it ten", "no, make it ten", "yes but on Thursday", "yes and invite Gran", "change it to ten", "what's on Friday?", "right", "mm", "do"])
    func theseAreNoYes(said: String) {
        #expect(OfferAnswer.read(said, to: SpokenOffer(.addAsked), isOwnWords: true) == nil, "\(said)")
        #expect(OfferAnswer.read(said, to: SpokenOffer(.changeAsked), isOwnWords: true) == nil, "\(said)")
    }

    /// Words from an email, a paste, Siri, a Shortcut or a brain are never a yes.
    @Test func onlyThePersonsOwnWordsAreAYes() {
        for kind in [OfferKind.addAsked, .changeAsked, .deleteAsked, .sendAsked] {
            #expect(OfferAnswer.read("yes", to: SpokenOffer(kind), isOwnWords: false) == nil)
        }
    }

    // MARK: The two levels

    static func dentistGoes(_ change: (inout SpokenYes.Change) -> Void = { _ in }) -> SpokenYes.Change {
        var deleted = Self.change(ProposedAction(tool: "calendar.delete", arguments: ["eventID": "e1"]), title: "Dentist")
        deleted.start = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 9))
        deleted.keptForUndo = true
        change(&deleted)
        return deleted
    }

    /// A delete asked for where a yes may do it although a file can't be seen.
    static func goesWithFileUnseen(_ change: SpokenYes.Change, level: SpokenYesLevel = .deleteAndSend) -> SpokenYes.Standing {
        SpokenYes.standing([change], in: room(), policy: policy(), level: level, now: now, calendar: calendar, withUnseenFile: true)
    }

    static func text(_ body: String, to: String = "Gran") -> SpokenYes.Change {
        SpokenYes.Change(action: ProposedAction(tool: "messages.draft", arguments: ["to": to, "body": body]), proposer: .onDeviceBrain)
    }

    @Test func aDinnerIsPlannedByAYes() {
        var dinner = Self.change(ProposedAction(tool: MealProposal.planTool, arguments: ["day": "2027-01-01", "slot": "dinner", "title": "Fish pie"]))
        #expect(Self.needsTap(Self.standing([dinner]), because: "read out"), "Nothing to say it with")
        dinner.sentence = "Plan dinner on Friday 1 January: Fish pie"
        #expect(Self.standing([dinner]) == .word(.addAsked, question: "I'll plan dinner on Friday 1 January: Fish pie. Shall I?"))
    }

    /// iOS doesn't say whether an event has a file attached, so the question says one can't be put back.
    @Test func aYesDeletesAnEventOnceTheFileHasBeenSpokenOf() {
        #expect(SpokenYes.Change(action: Self.dentist, proposer: .onDeviceBrain).mayHoldFile)
        guard case .word(.deleteAsked, let question) = Self.standing([Self.dentistGoes()], level: .deleteAndSend) else {
            Issue.record("It took a tap")
            return
        }
        #expect(question.contains("not a file attached to it"))
        #expect(SpokenYesLevel.deleteAndSend.label == "Deleting and sending too" && SpokenYesLevel.deleteAndSend.footer.contains("deleting an event"))
        #expect(!SpokenYesLevel.addAndPlan.footer.contains("deleting an event"))
    }

    @Test func withThatAllowedItSaysTheFileIsLost() {
        let question = "I'll delete Dentist on Friday 1 January at 09:00, in Family. You can put it back for 30 days, but not a file attached to it. Shall I?"
        #expect(Self.goesWithFileUnseen(Self.dentistGoes()) == .word(.deleteAsked, question: question))
        #expect(Self.needsTap(Self.goesWithFileUnseen(Self.dentistGoes(), level: .addAndPlan), because: "deletes something"))
        #expect(OfferAnswer.read("yes, delete it", to: SpokenOffer(.deleteAsked), isOwnWords: true) == .yes([]))
        #expect(OfferAnswer.read("don't delete it", to: SpokenOffer(.deleteAsked), isOwnWords: true) == .no)
    }

    @Test func noCopyMeansATap() {
        let noCopy = Self.dentistGoes { $0.keptForUndo = false }
        #expect(Self.needsTap(Self.standing([noCopy], level: .deleteAndSend), because: "couldn't keep a copy"))
        #expect(Self.needsTap(Self.goesWithFileUnseen(noCopy), because: "couldn't keep a copy"))
    }

    /// What Undo couldn't put back as it was, and what others would notice, keep the tap.
    @Test func guestsRepeatsAndSharedStillNeedATap() {
        for (change, why) in [(Self.dentistGoes { $0.repeats = true }, "more than one way"), (Self.dentistGoes { $0.copies = 2 }, "more than one way"),
                              (Self.dentistGoes { $0.hasGuests = true }, "invited"), (Self.dentistGoes { $0.isFromOthers = true }, "someone else wrote"),
                              (Self.dentistGoes { $0.isSharedOutside = true }, "outside the family"), (Self.dentistGoes { $0.action.fromMail = true }, "someone else wrote"),
                              (Self.dentistGoes { $0.proposer = .macApp }, "someone else wrote"), (Self.dentistGoes { $0.start = nil }, "read out"),
                              (Self.dentistGoes { $0.action.arguments["span"] = "future" }, "more than one way")] {
            #expect(Self.needsTap(Self.goesWithFileUnseen(change), because: why), "\(why)")
        }
        for tool in ToolDescriptor.all where tool.id.lowercased().contains("delete") && tool.id != "calendar.delete" {
            #expect(Self.needsTap(Self.standing([Self.change(ProposedAction(tool: tool.id, arguments: [:]))], level: .deleteAndSend), because: "deletes something"), "\(tool.id)")
        }
    }

    @Test func atTheFullerLevelAMessageIsFilledInByAYes() {
        #expect(Self.standing([Self.text("Running ten minutes late")], level: .deleteAndSend)
            == .word(.sendAsked, question: "I'll fill in a message to Gran, for you to send: \u{201C}Running ten minutes late\u{201D}. Shall I?"))
        #expect(Self.needsTap(Self.standing([Self.text("Running late")]), because: "leaves this device"))
        #expect(Self.needsTap(Self.standing([Self.text("Here's \u{A3}20 for the window cleaner")], level: .deleteAndSend), because: "money"))
        #expect(Self.needsTap(Self.standing([Self.text(String(repeating: "long ", count: 60))], level: .deleteAndSend), because: "read out"))
        #expect(Self.needsTap(Self.standing([Self.text("Hello", to: "")], level: .deleteAndSend), because: "read out"))
        #expect(Self.needsTap(Self.standing([Self.text("One"), Self.text("Two")], level: .deleteAndSend), because: "more than one to send"))
        #expect(Self.needsTap(Self.standing([Self.text("One"), Self.change(Self.dentist)], level: .deleteAndSend), because: "more than one kind"))
        #expect(Self.needsTap(SpokenYes.standing([Self.dentistGoes(), Self.change(Self.dentist)], in: Self.room(2), policy: Self.policy(), level: .deleteAndSend,
                                                 now: Self.now, calendar: Self.calendar, withUnseenFile: true), because: "more than one kind"))
    }

    /// At neither level: a Shortcut, money, the home, and what Inglenook does later by itself.
    @Test func atTheFullerLevelEverythingElseStillNeedsTheTap() {
        let may = SpokenYes.tools.union(SpokenYes.deletes).union(SpokenYes.sends)
        #expect(SpokenYes.deletes == ["calendar.delete"] && SpokenYes.sends == ["messages.draft", "mail.draft", "calendar.invite"])
        for tool in ToolDescriptor.all where !may.contains(tool.id) {
            guard case .tap = Self.standing([Self.change(ProposedAction(tool: tool.id, arguments: ["title": "Swimming"]), title: "Swimming")], level: .deleteAndSend) else {
                Issue.record("\(tool.id) was made by a yes")
                continue
            }
        }
        var room = Self.room()
        room.isChilds = true
        #expect(Self.needsTap(Self.standing([Self.dentistGoes()], in: room, level: .deleteAndSend), because: "child's device"))
        room = Self.room()
        room.isShared = true
        #expect(Self.needsTap(Self.standing([Self.text("Hello")], in: room, level: .deleteAndSend), because: "Anyone in the room"))
    }

    /// A delete is only said back to words that ask for one.
    @Test func aDeleteOrAMessageHasToBeAskedFor() {
        let gone = [Self.dentistGoes().action], said = [Self.text("Hello").action]
        for words in ["Delete the dentist on Friday", "cancel the dentist", "can you take the dentist off Friday", "Please remove the dentist"] {
            #expect(SpokenYes.wasAskedFor(gone, in: words), "\(words)")
        }
        for words in ["What's on Friday?", "The dentist is on Friday", "add the dentist on Friday", "don't delete the dentist", "move the dentist to ten"] {
            #expect(!SpokenYes.wasAskedFor(gone, in: words), "\(words)")
        }
        #expect(SpokenYes.wasAskedFor(said, in: "Text Gran hello") && SpokenYes.wasAskedFor(said, in: "can you tell Gran I'm late"))
        #expect(!SpokenYes.wasAskedFor(said, in: "When is Gran coming?") && !SpokenYes.wasAskedFor(said + gone, in: "text Gran and delete the dentist"))
    }

    @Test func theChoiceIsKeptAndOneThatCantBeReadIsTheStricter() throws {
        #expect(AppSettings.standard.spokenYes == .deleteAndSend)
        var app = AppSettings.standard
        app.spokenYes = .addAndPlan
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(app)).spokenYes == .addAndPlan)
        #expect(try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8)).spokenYes == .deleteAndSend)
        #expect(try JSONDecoder().decode(AppSettings.self, from: Data(#"{"spokenYes":"everything"}"#.utf8)).spokenYes == .addAndPlan)
    }

    // MARK: What it never does

    @Test func nothingIsDeletedByAYes() {
        for tool in ToolDescriptor.all where tool.id.lowercased().contains("delete") {
            let standing = Self.standing([Self.change(ProposedAction(tool: tool.id, arguments: ["eventID": "e1"]), title: "Swimming")])
            #expect(Self.needsTap(standing, because: "deletes something"), "\(tool.id)")
        }
    }

    @Test func nothingLeavesTheDeviceByAYes() {
        for tool in ["messages.draft", "mail.draft", "calendar.invite", "shortcuts.run"] {
            #expect(Self.needsTap(Self.standing([Self.change(ProposedAction(tool: tool, arguments: [:]))]), because: "leaves this device"), "\(tool)")
        }
        var guests = Self.change(Self.later, title: "Swimming")
        guests.hasGuests = true
        #expect(Self.needsTap(Self.standing([guests]), because: "invited"))
        var shared = Self.change(Self.dentist)
        shared.isSharedOutside = true
        #expect(Self.needsTap(Self.standing([shared]), because: "outside the family"))
    }

    @Test func nothingFromSomeoneElsesWordsIsMadeByAYes() {
        var others = Self.dentist, mail = Self.dentist
        others.fromOthers = true
        mail.fromMail = true
        #expect(Self.needsTap(Self.standing([Self.change(others)]), because: "someone else wrote"))
        #expect(Self.needsTap(Self.standing([Self.change(mail)]), because: "someone else wrote"))
        for proposer in [Proposer.capture, .pastedAnswer, .family, .macApp] {
            #expect(Self.needsTap(Self.standing([Self.change(Self.dentist, from: proposer)]), because: "someone else wrote"), "\(proposer)")
        }
        #expect(Self.needsTap(Self.standing([Self.change(Self.dentist, from: .skill)]), because: "That's a change"))
        var invited = Self.change(Self.later, title: "Party")
        invited.isFromOthers = true
        #expect(Self.needsTap(Self.standing([invited]), because: "someone else wrote"))
    }

    @Test func whatChangesLaterAndMoneyAndLocksNeedTheTap() {
        #expect(Self.needsTap(Self.standing([Self.change(ProposedAction(tool: CheckInChange.tool, arguments: [:]))]), because: "later by myself"))
        #expect(Self.needsTap(Self.standing([Self.change(ProposedAction(tool: HomeTools.automate, arguments: [:]))]), because: "later by myself"))
        #expect(Self.needsTap(Self.standing([Self.change(ProposedAction(tool: BuildTools.bill, arguments: ["title": "Car insurance"]))]), because: "money"))
        #expect(Self.needsTap(Self.standing([Self.change(ProposedAction(tool: HomeTools.secure, arguments: [:]))]), because: "a lock"))
        let paying = ProposedAction(tool: "reminders.create", arguments: ["title": "Pay the window cleaner \u{A3}20"])
        #expect(Self.needsTap(Self.standing([Self.change(paying)]), because: "money"))
    }

    /// Every action there is, against the short list a yes may make.
    @Test func onlyTheShortListIsEverMadeByAYes() {
        for tool in ToolDescriptor.all where !SpokenYes.tools.contains(tool.id) {
            guard case .tap = Self.standing([Self.change(ProposedAction(tool: tool.id, arguments: ["title": "Swimming"]), title: "Swimming")]) else {
                Issue.record("\(tool.id) was made by a yes")
                continue
            }
        }
        #expect(SpokenYes.tools == ["calendar.create", "calendar.update", "reminders.create", "reminders.update", "reminders.complete", MealProposal.shopTool, MealProposal.planTool,
                                     MealProposal.recipeTool, BuildTools.chore, MemoryItem.saveTool, ProfileBook.addTool])
        // Each of them stays on the device, whatever is added to the manifest later.
        for tool in SpokenYes.tools { #expect(ToolDescriptor.descriptor(tool)?.leavesDeviceTo == nil, "\(tool)") }
    }

    @Test func offReadOnlyOrNeverMeansNoYes() {
        for access in [AccessLevel.off, .read] {
            for action in [Self.dentist, Self.gran, Self.milk] {
                guard case .tap = Self.standing([Self.change(action)], policy: Self.policy(access)) else {
                    Issue.record("\(action.tool) at \(access)")
                    continue
                }
            }
        }
        guard case .tap = Self.standing([Self.change(Self.dentist)], policy: Self.policy(approvals: ["calendar.create": .never])) else {
            Issue.record("Never was passed over")
            return
        }
    }

    @Test func whereAnyoneCouldSayItTheTapStays() {
        var room = Self.room()
        room.isShared = true
        #expect(Self.needsTap(Self.standing([Self.change(Self.dentist)], in: room), because: "Anyone in the room"))
        room = Self.room()
        room.isChilds = true
        #expect(Self.needsTap(Self.standing([Self.change(Self.milk)], in: room), because: "child's device"))
        room = Self.room()
        room.isUnlocked = false
        #expect(Self.needsTap(Self.standing([Self.change(Self.dentist)], in: room), because: "locked"))
        room = Self.room()
        room.isPrivateChat = true
        #expect(Self.needsTap(Self.standing([Self.change(Self.dentist)], in: room), because: "private chat"))
    }

    /// Calendar's Everyone with Keep screen on is for the room, and the app says so each time it looks.
    @Test func theAppCountsEveryoneKeptOnScreenAsShared() throws {
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel+SpokenYes.swift")
        #expect(app.contains("isShared: docked != nil || dayDesk.sitter != nil || isUpForTheRoom"))
        #expect(app.contains("ScreenAwake.isForTheRoom"))
    }

    /// "Add milk to the shopping list" goes straight on the family's own list.
    @Test func shoppingWaitsForATapWhereOthersSeeItOrOnAChildsDevice() throws {
        #expect(SpokenYes.whyShoppingWaits(isSharedOutside: false, isChilds: false) == nil)
        for (shared, childs, why) in [(true, false, "outside the family"), (false, true, "child's device"), (true, true, "child's device")] {
            let words = try #require(SpokenYes.whyShoppingWaits(isSharedOutside: shared, isChilds: childs))
            #expect(Self.needsTap(.tap(words), because: why))
        }
        var vault = Vault.fresh
        #expect(!vault.shoppingIsSharedOutside)
        vault.meals.outsideLists = [OutsideList(kind: .reminders, listID: "groceries", name: "Groceries")]
        #expect(!vault.shoppingIsSharedOutside, "The family's own list")
        vault.sharedWithOthers = ["groceries"]
        #expect(vault.shoppingIsSharedOutside)
        vault.meals.outsideLists[0].access = .off
        #expect(!vault.shoppingIsSharedOutside)
    }

    /// The card comes before anything is added.
    @Test func theAppAsksBeforeItAddsShopping() throws {
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel+SpokenYes.swift")
        let body = try #require(OutsideClearingSourceTests.body(of: "func answerShopping(", in: app))
        let asks = try #require(body.range(of: "SpokenYes.whyShoppingWaits(")), adds = try #require(body.range(of: "shopAsAsked(names)"))
        #expect(asks.lowerBound < adds.lowerBound)
    }

    @Test func withSomethingElseWaitingTheTapStays() {
        #expect(Self.needsTap(Self.standing([Self.change(Self.dentist)], in: Self.room(2)), because: "Something else is waiting"))
        #expect(Self.needsTap(Self.standing([], in: Self.room(0)), because: "a change"))
    }

    @Test func whereTheCardHasAChoiceTheTapStays() {
        var one = Self.change(Self.later, title: "Swimming")
        one.repeats = true
        #expect(Self.needsTap(Self.standing([one]), because: "more than one way"))
        one.repeats = false
        one.copies = 2
        #expect(Self.needsTap(Self.standing([one]), because: "more than one way"))
        var weekly = Self.later
        weekly.arguments["repeats"] = "weekly"
        #expect(Self.needsTap(Self.standing([Self.change(weekly, title: "Swimming")]), because: "more than one way"))
    }

    /// Nothing is added by a yes that wasn't said whole.
    @Test func whatCantBeSaidWholeNeedsTheTap() {
        var action = Self.dentist
        action.arguments["title"] = String(repeating: "Dentist ", count: 12)
        #expect(Self.needsTap(Self.standing([Self.change(action)]), because: "read out"))
        action = Self.dentist
        action.arguments["start"] = "Friday-ish"
        #expect(Self.needsTap(Self.standing([Self.change(action)]), because: "read out"))
        action = Self.dentist
        action.arguments["title"] = "Dentist\nand something else"
        #expect(Self.needsTap(Self.standing([Self.change(action)]), because: "read out"))
        var nowhere = Self.change(Self.dentist)
        nowhere.place = nil
        #expect(Self.needsTap(Self.standing([nowhere]), because: "read out"))
        // An event that has gone has no name to say.
        #expect(Self.needsTap(Self.standing([Self.change(Self.later)]), because: "read out"))
    }

    // MARK: When

    @Test func aYesAfterAPauseIsForNothing() {
        #expect(SpokenYes.isFresh(asked: Self.now, now: Self.now.addingTimeInterval(30)))
        #expect(!SpokenYes.isFresh(asked: Self.now, now: Self.now.addingTimeInterval(SpokenYes.goodFor + 1)))
        #expect(!SpokenYes.isFresh(asked: Self.now, now: Self.now.addingTimeInterval(-60)))
        for words in [SpokenYes.tooLate, SpokenYes.elsewhere, SpokenYes.notHeard, SpokenYes.movedOn, SpokenYes.changed] {
            #expect(words.hasSuffix("so it needs your tap. The button is on the screen."))
        }
    }

    @Test func aYesCountsOnlyOnTheScreenItWasAskedOn() {
        let bar = TalkPlaces.Place.screen(UUID()), sheet = TalkPlaces.Place.sheet(UUID())
        var places = TalkPlaces()
        #expect(places.inFront == nil)
        places.came(.home)
        #expect(places.inFront == .home)
        // From its day to its conversation, one coming before the other goes.
        places.came(.home)
        places.went(.home)
        #expect(places.inFront == .home)
        // A sheet over it, such as an event.
        places.came(sheet)
        #expect(places.inFront == sheet)
        places.went(sheet)
        #expect(places.inFront == .home)
        // Another screen, then the conversation in a sheet over that, then something over the conversation.
        places.went(.home)
        places.came(bar)
        #expect(places.inFront == bar)
        places.came(sheet)
        places.came(.over)
        #expect(places.inFront == .over)
        places.came(.sheet(UUID()))
        #expect(places.inFront == nil)
        places.went(.home)
        #expect(places.inFront == nil)
    }

    // MARK: Whether it was asked for

    @Test(arguments: ["Add dentist Friday at 9", "Can you add the dentist for Friday at 9?", "Please put dentist in for Friday", "Dentist Friday at 9",
                      "I'd like to add the dentist on Friday", "What's on Friday, and add dentist at 9", "Don't forget the dentist on Friday at 9"])
    func theseAskForIt(said: String) {
        #expect(SpokenYes.wasAskedFor([Self.dentist], in: said), "\(said)")
    }

    /// Something a brain thought of by itself waits for the tap.
    @Test(arguments: ["What's on Friday?", "When is the dentist?", "Am I free on Friday", "What should I add for Friday?", "Is the dentist on Friday", "My tooth hurts",
                      "Don't add the dentist", "Tell me about the dentist", "Cancel the dentist", "Thanks"])
    func theseDoNot(said: String) {
        #expect(!SpokenYes.wasAskedFor([Self.dentist], in: said), "\(said)")
    }

    @Test func puttingItRightIsAskingForIt() {
        #expect(!SpokenYes.wasAskedFor([Self.dentist], in: "ten o'clock"))
        #expect(SpokenYes.wasAskedFor([Self.dentist], in: "ten o'clock", correcting: true))
        #expect(!SpokenYes.wasAskedFor([Self.dentist], in: "is ten better?", correcting: true))
        #expect(!SpokenYes.wasAskedFor([], in: "add dentist"))
    }

    /// The last question is always Inglenook's own.
    /// With no AI, a line that asks something has Ask under it, and one that is something to add doesn't.
    @Test(arguments: ["Has the school emailed about the trip?", "What's on tomorrow", "What shall we eat tonight?", "Is anyone free on Friday"])
    func theseAsk(said: String) { #expect(SpokenYes.readsAsQuestion(said), "\(said)") }

    @Test(arguments: ["", "  ", "Swimming Tuesday 5pm for Ella", "Add milk to the shopping list", "Can you add dentist Friday at 9", "Do not forget the bins"])
    func theseDoNotAsk(said: String) { #expect(!SpokenYes.readsAsQuestion(said), "\(said)") }

    @Test func theAnswerEndsWithTheQuestion() {
        let question = "I'll add Dentist. Shall I?"
        #expect(SpokenYes.reply("Adding it now.", to: "Add dentist Friday at 9", then: question) == question)
        #expect(SpokenYes.reply("Friday has swimming at four. Shall I add it, and email Gran?", to: "What's on Friday, and add dentist at 9", then: question)
            == "Friday has swimming at four.\n\n" + question)
        #expect(SpokenYes.reply("Anything else?", to: "What's on Friday and can you add dentist?", then: question) == question)
        #expect(SpokenYes.asksForChange("Add dentist Friday at 9") && !SpokenYes.asksForChange("What's on Friday?") && !SpokenYes.asksForChange("I'm bored"))
    }

    // MARK: Undo

    @Test(arguments: ["undo", "Undo that", "undo it please", "No, take it off", "oh no, take that off", "take it off",
                      "Actually undo that", "put it back"])
    func theseUndo(said: String) { #expect(UndoWords.asks(said), "\(said)") }

    @Test(arguments: ["no", "take the bins out", "undo the last three", "delete it", "yes", "take it off and add swimming", ""])
    func theseDoNotUndo(said: String) { #expect(!UndoWords.asks(said), "\(said)") }

    @Test func aPlainNoIsNotAnUndo() {
        #expect(UndoWords.isPlainNo("No") && UndoWords.isPlainNo("no thanks") && UndoWords.isPlainNo("oh, no"))
        #expect(!UndoWords.isPlainNo("no, make it ten") && !UndoWords.isPlainNo("") && !UndoWords.isPlainNo("please"))
    }
}
