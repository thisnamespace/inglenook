import Foundation
import InglenookCore

/// "What's on on Saturday?" and "What's left to do?" in Ask and hands-free, answered by plain code from
/// what Inglenook reads on the device (`DiaryQuestion`): no brain, nothing sent, and no wait. Only when a
/// question is wholly understood. The rest goes to the brain as before.
extension AppModel {
    func answerDiary(_ text: String, exchange id: Exchange.ID, spoken: Bool) -> Bool {
        #if DEBUG
        // A UI test's scripted brain is there to be asked.
        if isUITest, UITestBrain.mode == .scripted { return false }
        #endif
        let index = exchanges.firstIndex { $0.id == id } ?? 0
        let before = index > 0 ? exchanges[index - 1].diary : nil
        let names = Dictionary(vault.profiles.people.map { ($0.name, $0.alsoCalled) }, uniquingKeysWith: { first, _ in first })
        let now = Date(), calendar = Calendar.current
        guard let question = DiaryQuestion.read(text, after: before, people: names, now: now, calendar: calendar) else { return false }
        let aloud = spoken || vault.readAnswersAloud
        let written: String, said: String, items: [ContextItem]
        switch question.about {
        case .events:
            // Off, or refused by iOS: the usual way says so, with the switch in place. Not read is not free.
            guard vault.policy.allows(.read, on: .calendar), !systemRefusesCalendars else { return false }
            let found = DiaryAnswer.events(question, in: events(from: question.days.start, to: question.days.end), now: now, calendar: calendar)
            let mayBeHeard = found.filter { !vault.onlyMe.isPrivate($0) }
            written = DiaryAnswer.words(question, events: found, now: now, calendar: calendar)
            said = DiaryAnswer.words(question, events: mayBeHeard, hidden: found.count - mayBeHeard.count, now: now, calendar: calendar)
            items = found.map { $0.contextItem() }
        case .toDo:
            guard vault.policy.allows(.read, on: .reminders), !systemRefusesReminders else { return false }
            let found = DiaryAnswer.reminders(question, in: reminders, calendar: calendar)
            let mayBeHeard = found.filter { !vault.onlyMe.isPrivate($0) }
            written = DiaryAnswer.words(question, reminders: found, now: now, calendar: calendar)
            said = DiaryAnswer.words(question, reminders: mayBeHeard, hidden: found.count - mayBeHeard.count, now: now, calendar: calendar)
            // The rows are the real reminders, found by id (`MentionedItemRow`).
            items = found.map { ContextItem(id: $0.id, source: .reminders, title: $0.title) }
        }
        answer(id, reply: written, web: nil, diary: question, showing: Array(items.prefix(6)))
        // So that "move it to Sunday" is understood next. Only by Apple's on-device brain: what a cloud
        // brain may see of the calendar is less than this says (rule 8).
        let brain = brain(for: .ask).kind
        if brain == .onDevice { remember(question: text, reply: written, for: brain) }
        if aloud { AnswerSpeaker.shared.speak(said, voice: vault.voice) }
        return true
    }
}
