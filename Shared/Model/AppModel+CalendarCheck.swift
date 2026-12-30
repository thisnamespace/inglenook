import Foundation
import InglenookCore

// "Can you fix my calendar?", "Why is everything in twice?" and "Any clashes?" in the conversation (Michael,
// 30 Dec 2026), answered by plain code from what Tidy and the clash finder see over the next three months
// (`CalendarCheck`). No brain is asked and nothing is sent. Hiding a calendar changes only what Inglenook
// shows. Deleting is Tidy's, where each batch waits for a tap (rule 4).

/// A turn about the state of the calendar. In memory only, and nothing in it is kept (rule 6).
struct CalendarCheckTurn {
    var question: CalendarCheckQuestion
    var check: CalendarCheck
}

extension AppModel {
    /// Takes a question about what is wrong with the calendar. False for any other, and with Calendars off or
    /// refused by iOS: the usual way says so, with the switch in place.
    func answerCalendarCheck(_ text: String, exchange id: Exchange.ID, spoken: Bool) async -> Bool {
        #if DEBUG
        // A UI test's scripted brain is there to be asked, unless the calendar is what is being tested.
        if isUITest, UITestBrain.mode == .scripted, !CalendarCheckSeed.isOn { return false }
        #endif
        let now = Date(), calendar = Calendar.current
        let names = Dictionary(vault.profiles.people.map { ($0.name, $0.alsoCalled) }, uniquingKeysWith: { first, _ in first })
        guard let question = CalendarCheckQuestion.read(text, people: names, now: now, calendar: calendar),
              vault.policy.allows(.read, on: .calendar), !systemRefusesCalendars else { return false }
        let mark = openMark
        var library = await sources.tidyLibrary(now: now)
        guard stillOpen(mark), isHere(id) else { return true }
        let span = question.span(now: now, calendar: calendar)
        var found = events(from: span.start, to: span.end)
        #if DEBUG
        if CalendarCheckSeed.isOn {
            library = CalendarCheckSeed.library(now: now)
            found = SameEvent.merge(CalendarCheckSeed.events(now: now), hidden: vault.hiddenCalendars.hidden)
        }
        #endif
        // Copies in different people's calendars are each person's own, as on the Tidy screen.
        library.personTags = vault.personTags
        let findings = TidyRules.findings(in: library, now: now, calendar: calendar)
        func look(_ events: [FamilyEvent]) -> CalendarCheck {
            CalendarCheck.look(question, events: events, calendars: library.calendars, findings: findings, personTags: vault.personTags,
                               defaultCalendarID: library.defaultCalendarID, now: now, calendar: calendar)
        }
        let check = look(found)
        let words = CalendarCheckAnswer.words(question, check, now: now, calendar: calendar)
        answer(id, reply: words, web: nil, plainly: true, calendarCheck: CalendarCheckTurn(question: question, check: check))
        // As for a question about the day: a cloud brain may see less of the calendar than this says (rule 8).
        if brain(for: .ask).kind == .onDevice { remember(id, question: text, reply: words, for: .onDevice) }
        // Nothing that is only yours is said to the room.
        let heard = spoken || vault.readAnswersAloud ? look(found.filter { !vault.onlyMe.isPrivate($0) }) : check
        offerToHide(spoken ? heard.doubled : check.doubled, question: question, after: id)
        if spoken || vault.readAnswersAloud {
            AnswerSpeaker.shared.speak(CalendarCheckAnswer.words(question, heard, aloud: true, now: now, calendar: calendar), voice: vault.voice)
        }
        return true
    }

    /// "Hide one?", answered with a word as well as the button. Hiding is Inglenook's own, and undone with Show again.
    private func offerToHide(_ doubled: [CalendarCheck.Doubled], question: CalendarCheckQuestion, after id: Exchange.ID) {
        guard !question.onlyClashes, !doubled.isEmpty else { return }
        offer(SpokenOffer(.hideCalendar, choices: doubled.map { SpokenOffer.Choice(id: $0.id, name: $0.hide.title) }), after: id, wasAsked: true) { _ in
            "OK, they both stay."
        } accept: { model, chosen, _ in
            let pairs = doubled.filter { chosen.contains($0.id) }
            for pair in pairs { await model.hideCalendar(pair.hide.id, keeping: pair.keep.id) }
            return .say(CalendarCheckAnswer.hidden(pairs.map(\.hide.title)))
        }
    }

    /// Whether a calendar is hidden in Inglenook.
    func isHidden(_ calendarID: String) -> Bool { vault.hiddenCalendars.hidden[calendarID] != nil }

    /// Hides one of two calendars that hold the same events, in Inglenook only. Show again is beside it, and in
    /// Settings, Connections, Calendars.
    func hideCalendar(_ id: String, keeping keeper: String) async {
        update { $0.hiddenCalendars.hide(id, keeping: keeper) }
        await refresh()
    }
}

#if DEBUG
/// "-InglenookSeedCalendarCheck": three invented calendars, two with the same events, a clash and nothing else,
/// or with "-InglenookSeedQuiet" one tidy calendar.
enum CalendarCheckSeed {
    static let isOn = ProcessInfo.processInfo.arguments.contains("-InglenookSeedCalendarCheck")
    static let isQuiet = ProcessInfo.processInfo.arguments.contains("-InglenookSeedQuiet")

    private static func start(_ day: Int, _ hour: Int, now: Date) -> Date {
        let first = Calendar.current.startOfDay(for: now)
        return Calendar.current.date(byAdding: DateComponents(day: day, hour: hour), to: first) ?? first
    }

    static func vault(_ fresh: Vault) -> Vault {
        var vault = fresh
        vault.policy.set(Grant(access: .readWrite), for: .calendar)
        vault.personTags = ["seed-family": "Ella", "seed-school": "Ella"]
        return vault
    }

    static func events(now: Date) -> [FamilyEvent] {
        func event(_ title: String, _ day: Int, _ hour: Int, _ calendar: String, _ name: String) -> FamilyEvent {
            FamilyEvent(id: "\(title)-\(day)-\(calendar)", title: title, start: start(day, hour, now: now), end: start(day, hour + 1, now: now),
                        calendarID: calendar, calendarTitle: name, person: calendar == "seed-copy" ? nil : "Ella")
        }
        let own = [event("Choir", 2, 16, "seed-family", "Family"), event("Vet for Percy", 5, 10, "seed-family", "Family")]
        guard !isQuiet else { return own }
        return own + [event("Choir", 2, 16, "seed-copy", "Family"), event("Vet for Percy", 5, 10, "seed-copy", "Family"),
                      event("Swimming gala", 2, 16, "seed-school", "School")]
    }

    static func library(now: Date) -> TidyLibrary {
        let all = [TidyCalendar(id: "seed-family", title: "Family", accountID: "1", accountTitle: "iCloud"),
                   TidyCalendar(id: "seed-copy", title: "Family", accountID: "2", accountTitle: "Google"),
                   TidyCalendar(id: "seed-school", title: "School", accountID: "1", accountTitle: "iCloud")]
        let held = events(now: now).map { TidyEvent(id: $0.id, title: $0.title, start: $0.start, end: $0.end, calendarID: $0.calendarID) }
        return TidyLibrary(calendars: isQuiet ? Array(all.prefix(1)) : all, events: held, defaultCalendarID: "seed-family")
    }
}
#endif
