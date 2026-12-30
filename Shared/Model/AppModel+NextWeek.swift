import Foundation
import InglenookCore

/// One question a week, to the adult whose device this is (agreed by Michael, 30 Dec 2026): "What would make next
/// week easier?" Plain code on the vault (`NextWeekBook`). An answer goes to no brain unless the person taps for
/// ideas, and a turn about it isn't kept with the conversation (`AskResult.staysHere`).
extension AppModel {
    var nextWeekOn: Bool { state == .unlocked && isGrownUpsDevice && vault.nextWeek.isOn }

    /// What home asks now, or nil.
    func nextWeekAsking(now: Date = Date()) -> NextWeekAsking? {
        nextWeekOn ? vault.nextWeek.asking(now: now, calendar: .current) : nil
    }

    /// Changes it, then plans its notification again.
    func setNextWeek(_ change: (inout NextWeekBook) -> Void) {
        guard state == .unlocked, isGrownUpsDevice else { return }
        var book = vault.nextWeek
        change(&book)
        guard book != vault.nextWeek else { return }
        update { $0.nextWeek = book }
        Task { await syncMovement() }
    }

    /// A notification that evening too, for whoever asks for one. iOS asks about notifications the first time.
    func setNextWeekNudge(on: Bool) async {
        let mark = openMark
        if on, !isUITest { movement.notificationsRefused = !(await BriefingScheduler.requestPermission()) }
        guard stillOpen(mark) else { return }
        setNextWeek { $0.notifies = on }
    }

    /// At each unlock: an answer that waited too long to be asked about goes.
    func tidyNextWeek(now: Date = Date()) {
        let book = vault.nextWeek.tidied(now: now, calendar: .current)
        if book != vault.nextWeek { update { $0.nextWeek = book } }
    }

    /// What an answer came to.
    enum NextWeekOutcome {
        /// Kept, with what it could become, each on a tap.
        case kept([NextWeekOffer])
        /// "Nothing", which is a good answer.
        case nothing
        /// About how they are and not about the week: nothing is kept, and support is offered.
        case hard
        case problem(String)
    }

    func answerToNextWeek(_ words: String, now: Date = Date()) -> NextWeekOutcome {
        guard nextWeekOn else { return .problem(NextWeekProblem.off.localizedDescription) }
        if NextWeekStrain.spots(words) {
            setNextWeek { $0.skip(now: now, calendar: .current) }
            return .hard
        }
        if NextWeekOffers.isNothing(words) {
            setNextWeek { $0.skip(now: now, calendar: .current) }
            return .nothing
        }
        var book = vault.nextWeek
        do { try book.keep(words, now: now, calendar: .current) } catch { return .problem(error.localizedDescription) }
        setNextWeek { $0 = book }
        return .kept(nextWeekOffers(for: words, now: now))
    }

    /// What plain code can make of it, from the calendar as it is now, and only where Inglenook may write.
    private func nextWeekOffers(for words: String, now: Date) -> [NextWeekOffer] {
        let end = Calendar.current.date(byAdding: .day, value: 8, to: now) ?? now
        var isInvented = false
        #if DEBUG
        // The invented calendar isn't one iOS knows, so none of it could be offered in a shot.
        isInvented = NextWeekSeed.isOn
        #endif
        let changeable = canWriteCalendar ? events(from: now, to: end).filter { isInvented || canChange($0) } : []
        let adults = vault.profiles.people.filter { $0.stage == .adult && $0.id != vault.profiles.owner }
        let names = Dictionary(adults.map { ($0.name, $0.alsoCalled) }, uniquingKeysWith: { first, _ in first })
        return NextWeekOffers.offers(for: words, events: changeable, adults: names, now: now, calendar: .current).filter { offer in
            switch offer {
            case .toDo, .job: canWriteReminders
            case .move, .drop: true
            }
        }
    }

    /// The event an offer is about, read again as it is tapped.
    func nextWeekEvent(_ id: String, now: Date = Date()) -> FamilyEvent? {
        let end = Calendar.current.date(byAdding: .day, value: 8, to: now) ?? now
        return events(from: now, to: end).first { $0.id == id }
    }

    // MARK: In the conversation

    /// "Ask me about next week", and the answer to it, with no brain. False for anything else, which goes on as usual.
    func answerNextWeek(_ asked: String, exchange id: Exchange.ID, spoken: Bool, handedOver: Bool) -> Bool {
        guard nextWeekOn else { return false }
        let index = exchanges.firstIndex { $0.id == id } ?? 0
        let before = index > 0 ? exchanges[index - 1].nextWeek?.asked : nil
        guard let said = NextWeekAsk.read(asked, after: before) else { return false }
        func finish(_ words: String, _ turn: NextWeekTurn) -> Bool {
            answer(id, reply: words, web: nil, plainly: true)
            keepHere(id, nextWeek: turn)
            if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice, plainly: true) }
            return true
        }
        switch said {
        case .ask:
            if case .helped(let last)? = nextWeekAsking() { return finish(NextWeekWords.helped(last), NextWeekTurn(asked: .helped(last))) }
            return finish(NextWeekBook.question, NextWeekTurn(asked: .question))
        // In a private chat neither of these is noted.
        case .helped where privateChat != nil, .skip where privateChat != nil:
            return finish("OK.", NextWeekTurn())
        case .helped:
            setNextWeek { $0.forgetAnswer() }
            guard nextWeekAsking() == .question else { return finish("OK.", NextWeekTurn()) }
            return finish("OK. " + NextWeekBook.question, NextWeekTurn(asked: .question))
        case .skip:
            setNextWeek { $0.skip(now: Date(), calendar: .current) }
            return finish(NextWeekWords.skipped, NextWeekTurn())
        case .answer(let words):
            // A Shortcut, or something pasted, can hold anyone's words.
            if handedOver { return finish(NextWeekWords.handedOver, NextWeekTurn()) }
            switch answerToNextWeek(words) {
            case .kept(let offers):
                return finish(offers.isEmpty ? NextWeekWords.noted : NextWeekWords.noted + " " + NextWeekWords.offers, NextWeekTurn(offers: offers))
            case .nothing: return finish(NextWeekWords.nothing, NextWeekTurn())
            case .hard: return finish(NextWeekWords.hard + " " + NextWeekWords.someoneToTalkTo, NextWeekTurn(isHard: true))
            case .problem(let why): return finish(why, NextWeekTurn())
            }
        }
    }
}

/// What a turn about next week asked, and what goes under it. In memory only.
struct NextWeekTurn: Equatable {
    var asked: NextWeekAsking?
    var offers: [NextWeekOffer] = []
    var isHard = false

    var hasRows: Bool { !offers.isEmpty || isHard }
}

#if DEBUG
/// "-InglenookSeedNextWeek" beside "-InglenookSeedBoard": the question is on, and waiting since yesterday evening.
/// With "-InglenookSeedNextWeekHelped" there is an invented answer from last week, to ask about first. Calendars
/// and Reminders are Read and write, so an answer has something to become. "-InglenookOpenSettings" opens
/// `nextweek`, its settings, `nextweekask`, the question, `nextweekoffers`, what an answer could become, and
/// `nextweekhard`, what comes in its place.
enum NextWeekSeed {
    static let isOn = BoardSeed.isOn && ProcessInfo.processInfo.arguments.contains("-InglenookSeedNextWeek")
    private static let asksIfItHelped = isOn && ProcessInfo.processInfo.arguments.contains("-InglenookSeedNextWeekHelped")

    static func vault(_ fresh: Vault, now: Date) -> Vault {
        var vault = fresh
        let calendar = Calendar.current
        func ago(_ days: Int, hour: Int) -> Date {
            let day = calendar.date(byAdding: .day, value: -days, to: now) ?? now
            return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
        }
        if vault.profiles.owner == nil { vault.profiles.owner = vault.profiles.people.first { $0.name == "Sam" }?.id }
        vault.policy.set(Grant(access: .readWrite), for: .calendar)
        vault.policy.set(Grant(access: .readWrite), for: .reminders)
        vault.nextWeek.turn(on: true, now: ago(20, hour: 12), calendar: calendar)
        vault.nextWeek.choose(weekday: calendar.component(.weekday, from: ago(1, hour: 12)), minutes: 19 * 60)
        if asksIfItHelped { try? vault.nextWeek.keep("fewer clubs after school", now: ago(8, hour: 20), calendar: calendar) }
        return vault
    }
}
#endif
