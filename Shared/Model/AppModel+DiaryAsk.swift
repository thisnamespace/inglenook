import Foundation
import InglenookCore

/// "What's on on Saturday?", "What's left to do?", "What's for tea?" and "What's on the shopping list?" in Ask and hands-free, answered by plain code from
/// what Inglenook reads on the device (`DiaryQuestion`, `MealQuestion`): no brain, nothing sent, and no wait. Only when a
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
        let aloud = spoken || vault.readAnswersAloud
        // "We've got half a cabbage and some mince": your own words, noted as you say them.
        if let noted = notePantry(text, now: now, calendar: calendar) {
            finishPlainly(text, words: noted + " Change it in Meals, What we have in.", said: noted, exchange: id, aloud: aloud)
            return true
        }
        // The meal plan and the shopping list are Inglenook's own, so there is no source to be off.
        if let meal = MealQuestion.read(text, now: now, calendar: calendar) {
            let people = Dictionary(vault.profiles.people.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
            finishPlainly(text, words: MealAnswer.words(meal, meals: vault.meals, names: people, now: now, calendar: calendar), exchange: id, aloud: aloud)
            return true
        }
        // Something to do in some free time: who is free, their ages and likes, and the weather (`FreeTimeQuestion`).
        if let free = FreeTimeQuestion.read(text, people: vault.profiles.people, now: now, calendar: calendar) {
            finishPlainly(text, words: freeTimeWords(free, now: now, calendar: calendar), exchange: id, aloud: aloud)
            return true
        }
        guard let question = DiaryQuestion.read(text, after: before, people: names, now: now, calendar: calendar) else { return false }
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
        finishPlainly(text, words: written, said: said, exchange: id, diary: question, items: Array(items.prefix(6)), aloud: aloud)
        return true
    }

    private func finishPlainly(_ text: String, words: String, said: String? = nil, exchange id: Exchange.ID,
                               diary: DiaryQuestion? = nil, items: [ContextItem] = [], aloud: Bool) {
        answer(id, reply: words, web: nil, diary: diary, showing: items, plainly: true)
        // So that "move it to Sunday" is understood next. Only by Apple's on-device brain: what a cloud
        // brain may see of the calendar is less than this says (rule 8).
        let brain = self.brain(for: .ask).kind
        if brain == .onDevice { remember(id, question: text, reply: words, for: brain) }
        if aloud { AnswerSpeaker.shared.speak(said ?? words, voice: vault.voice) }
    }
}
