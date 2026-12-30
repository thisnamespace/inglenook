import Foundation
import InglenookCore

/// Firsts, and questions to ask (agreed by Michael, 30 Dec 2026). Plain code on the vault, for the parents. What
/// is said in the conversation is read here before any brain is asked, and the turn stays on this device
/// (`AskResult.staysHere`): it isn't kept with the conversation, told to a brain later or handed to the Claude app.
extension AppModel {
    var isGrownUpsDevice: Bool { vault.profiles.ownerProfile?.stage != .child }

    /// On a grown-up's device. On a child's own there is nothing to see, say or add.
    var mayKeepFirsts: Bool { state == .unlocked && isGrownUpsDevice }

    /// The children in People, in the family's order.
    var firstsChildren: [FamilyProfile] { vault.profiles.people.filter { $0.stage == .child } }

    /// Whether Home's menu has a place for them: a child to keep them for, or something kept.
    var showsFirsts: Bool { mayKeepFirsts && (!firstsChildren.isEmpty || !vault.firsts.isEmpty) }

    /// Changes them and nothing else. Returns why not, in words for the screen, or nil.
    @discardableResult
    func changeFirsts(_ change: (inout FirstsBook) throws -> Void) -> String? {
        guard mayKeepFirsts else { return nil }
        var book = vault.firsts
        do { try change(&book) } catch { return error.localizedDescription }
        guard book != vault.firsts else { return nil }
        update { $0.setFirsts(book, now: Date()) }
        // The other parent's phone sees it soon, if they are shared.
        if vault.family?.sharing.firsts == true || vault.family?.sharing.stories == true { syncFamilyIfOn() }
        return nil
    }

    // MARK: Home

    /// "Health visitor on Thursday: 3 questions", from the calendar as it is now. Nil with none, or put away.
    func questionsVisit(now: Date = Date()) -> QuestionVisit? {
        guard mayKeepFirsts, vault.policy.allows(.read, on: .calendar) else { return nil }
        return vault.firsts.visit(in: events, children: firstsChildren, now: now, calendar: .current)
    }

    /// A child whose birthday is today, with something kept from about now in an earlier year, in their firsts or a story.
    func birthdayLookBack(now: Date = Date()) -> FamilyProfile? {
        guard mayKeepFirsts, !vault.firsts.firsts.isEmpty || !vault.stories.stories.isEmpty else { return nil }
        var birthdays: [CalendarBirthday] = []
        if vault.policy.allows(.read, on: .calendar) {
            let ids = sources.birthdayCalendarIDs()
            birthdays = events.filter { NudgeBuilder.isBirthday($0, birthdayCalendarIDs: ids) }.map { CalendarBirthday(title: $0.title, date: $0.start) }
        }
        return vault.birthdayToLookBack(calendarBirthdays: birthdays, now: now, calendar: .current)
    }

    func putAwayFirstsCard(_ key: String) {
        changeFirsts { $0.dismiss(card: key, now: Date(), calendar: .current) }
    }

    // MARK: In the conversation

    /// Whether plain code answers this and keeps it here, so nothing offers to ask it again somewhere else.
    func staysHere(_ question: String) -> Bool {
        FirstsAsk.read(question, people: vault.profiles.people, follows: true, now: Date(), calendar: .current) != nil
            || (nextWeekOn && NextWeekAsk.read(question, after: nil) != nil) || isAboutBooks(question)
            || StoriesAsk.read(question, in: vault, follows: true, now: Date(), calendar: .current) != nil
            || (vault.homeAbilitiesOn && HomeAbilityMatch.isAboutPhotos(question))
            || isAboutAWay(question)
    }

    /// "Ottilie took her first steps today", "Read me my questions" and "Is this normal?", with no brain. False for
    /// anything else, which goes on as usual.
    func answerFirsts(_ asked: String, exchange id: Exchange.ID, spoken: Bool, handedOver: Bool) -> Bool {
        let now = Date(), calendar = Calendar.current
        let index = exchanges.firstIndex { $0.id == id } ?? 0
        let follows = index == 0 || exchanges[index - 1].firsts != nil
        guard let ask = FirstsAsk.read(asked, people: vault.profiles.people, follows: follows, now: now, calendar: calendar) else { return false }
        func finish(_ words: String, said: String? = nil, _ turn: FirstsTurn) -> Bool {
            answer(id, reply: words, web: nil, plainly: true)
            keepHere(id, firsts: turn)
            if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(said ?? words, voice: vault.voice, plainly: true) }
            return true
        }
        guard mayKeepFirsts else {
            // On a child's own device: nothing is kept, and it is still never judged.
            guard case .cannotJudge(_, let urgent) = ask else { return false }
            return finish(urgent ? FirstsWords.cannotJudgeUrgent : FirstsWords.cannotJudge, .plain)
        }
        func name(_ child: FamilyProfile.ID) -> String { vault.profiles.profile(child)?.name ?? "your child" }
        switch ask {
        case .keep(let draft):
            guard let child = draft.childID else {
                guard !firstsChildren.isEmpty else { return finish(FirstsWords.noChildYet, .plain) }
                return finish(FirstsWords.whichChild, .which(draft))
            }
            // A Shortcut can pass anyone's words, so those wait for a tap (rule 4).
            if handedOver { return finish(FirstsWords.handedOver, .which(draft)) }
            var kept: ChildFirst?
            let before = Set(vault.firsts.firsts.map(\.id))
            if let problem = changeFirsts({ kept = try $0.add(draft.line, on: draft.day, for: child, now: now, calendar: calendar) }) {
                return finish(problem + " Nothing was sent.", .child(child))
            }
            guard let made = kept else { return false }
            return finish(FirstsWords.kept(made, name: name(child), now: now, calendar: calendar),
                          said: FirstsWords.keptAloud(made, name: name(child), now: now, calendar: calendar),
                          before.contains(made.id) ? .child(child) : .kept(made.id))
        case .add(let draft):
            if handedOver { return finish(FirstsWords.handedOver, .waiting(draft)) }
            var added: ChildQuestion?
            let before = Set(vault.firsts.questions.map(\.id))
            if let problem = changeFirsts({ added = try $0.ask(draft.text, to: draft.to, about: draft.childID, now: now) }) {
                return finish(problem + " Nothing was sent.", .questions(draft.to))
            }
            guard let made = added else { return false }
            return finish(FirstsWords.added(made), said: FirstsWords.addedAloud(made), before.contains(made.id) ? .questions(draft.to) : .asked(made.id))
        case .readOut(let who):
            return finish(FirstsWords.read(vault.firsts.waiting(for: who), for: who) { vault.profiles.profile($0)?.name }, .questions(who))
        case .lookBack(let child):
            return finish(FirstsWords.lookBack(vault.lookBack(at: child, now: now, calendar: calendar).firsts, name: name(child), calendar: calendar), .child(child))
        case .find(let words, let child, let sure):
            let found = vault.firsts.find(words, of: child)
            guard sure || !found.isEmpty else { return false }
            return finish(FirstsWords.found(found, name: name(child), calendar: calendar), .child(child))
        case .cannotJudge(let draft, let urgent):
            let words = urgent ? FirstsWords.cannotJudgeUrgent : FirstsWords.cannotJudge
            guard let draft, !handedOver else { return finish(words, .waiting(nil)) }
            _ = finish(staysNote + words + FirstsWords.offersToAdd, .waiting(draft))
            // Inglenook's own data, and it can be taken back, so a yes in words is enough (rule 4).
            offer(SpokenOffer(.addQuestion), after: id, wasAsked: true) { _ in "OK, I've left it." } accept: { model, _, _ in
                .say(model.changeFirsts { try $0.ask(draft.text, to: draft.to, about: draft.childID, now: Date()) } ?? "Added to your questions.")
            }
            return true
        }
    }

    // MARK: With the family

    /// Switches sharing them with the other parent on or off on this phone, then syncs.
    func setFamilyFirsts(_ on: Bool) async {
        guard vault.family?.replica != nil else { return }
        update { $0.family?.setSharingFirsts(on) }
        await syncFamily()
    }
}

/// What a turn about firsts or questions has under it. It holds identifiers, and words only until they are kept.
/// In memory only.
enum FirstsTurn: Equatable {
    /// Just kept, with Undo.
    case kept(ChildFirst.ID)
    /// Just added to the questions, with Undo.
    case asked(ChildQuestion.ID)
    /// Not kept yet: a child to choose, or words that came from Siri or a Shortcut.
    case which(FirstDraft)
    /// A question to add on a tap, or room to write one.
    case waiting(QuestionDraft?)
    case child(FamilyProfile.ID)
    case questions(QuestionFor?)
    case plain
}

#if DEBUG
/// Invented firsts: "-InglenookSeedFirsts" beside "-InglenookSeedBoard", in a UI test's throwaway vault only (rule
/// 7). Ottilie has some from this year and last, and there are questions for a health visitor who comes in two
/// days. With "-InglenookSeedBirthday" it is her birthday. With "-InglenookSeedQuiet" there is one first and no
/// question. "-InglenookOpenSettings" opens `firsts`, `childfirsts`, `newfirst`, `lookback`, `questions` or
/// `newquestion`. Without this seed `firsts` is the empty screen.
enum FirstsSeed {
    static let isOn = BoardSeed.isOn && ProcessInfo.processInfo.arguments.contains("-InglenookSeedFirsts")
    private static let isBirthday = isOn && ProcessInfo.processInfo.arguments.contains("-InglenookSeedBirthday")

    static func vault(_ fresh: Vault, now: Date) -> Vault {
        var vault = fresh
        let calendar = Calendar.current
        guard let sam = vault.profiles.people.first(where: { $0.name == "Sam" }),
              let ottilie = try? vault.profiles.addProfile(named: "Ottilie", stage: .child) else { return vault }
        vault.profiles.owner = sam.id
        func ago(_ days: Int, years: Int = 0) -> String {
            let then = calendar.date(byAdding: .year, value: -years, to: now) ?? now
            return MealDay.stamp(calendar.date(byAdding: .day, value: -days, to: then) ?? then, calendar: calendar)
        }
        func keep(_ line: String, _ words: String = "", on day: String, justMe: Bool = false) {
            _ = try? vault.firsts.add(line, words: words, on: day, for: ottilie.id, justMe: justMe, now: now, calendar: calendar)
        }
        keep("Took her first steps", "From the sofa to Gran, and sat down laughing.", on: ago(4))
        guard !BoardSeed.isQuiet else { return vault }
        keep("Said \u{201C}duck\u{201D} to the pigeons", on: ago(20))
        keep("Slept through the night", on: ago(41), justMe: true)
        keep("Laughed at the dog", "Robin's dog, for ten minutes.", on: ago(3, years: 1))
        keep("First tooth came through", on: ago(9, years: 1))
        _ = try? vault.firsts.ask("Is she having enough naps?", to: .healthVisitor, about: ottilie.id, now: now)
        _ = try? vault.firsts.ask("When is the next weigh-in?", to: .healthVisitor, now: now)
        _ = try? vault.firsts.ask("What does she eat at lunch?", to: .nursery, about: ottilie.id, now: now)
        if let asked = try? vault.firsts.ask("Which cup should we try?", to: .healthVisitor, about: ottilie.id, now: now) {
            try? vault.firsts.change(asked.id, text: asked.text, to: .healthVisitor, about: ottilie.id, answer: "An open one, with a little water in it.",
                                     justMe: false, now: now)
            vault.firsts.tick(asked.id, asked: true, now: now, calendar: calendar)
        }
        if isBirthday {
            let today = calendar.dateComponents([.day, .month], from: now)
            vault.gifts.people.append(GiftPerson(name: "Ottilie", profileID: ottilie.id, birthday: GiftBirthday(day: today.day ?? 1, month: today.month ?? 1)))
        }
        return vault
    }

    /// The health visitor, in two days, for the card on home.
    static func events(now: Date) -> [FamilyEvent] {
        guard isOn, !BoardSeed.isQuiet, let day = Calendar.current.date(byAdding: .day, value: 2, to: now),
              let start = Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: day) else { return [] }
        return [FamilyEvent(id: "seed-health-visitor", title: "Health visitor", start: start, end: start.addingTimeInterval(45 * 60),
                            calendarID: "seed-family", calendarTitle: "Home")]
    }
}
#endif
