import Foundation
import InglenookCore

// Ask about this (Michael's decision, 1 Jan 2027). A page sets the chip, `say` asks here whether a question is about it, and
// `ask` shows the brain that one thing past the same gate as everything else. What it says, who may be told and how much is
// `AskSubject` in the core. Nothing is kept: a turn is its words, never the chip's.
extension AppModel {
    /// Whether a page offers the row: there is an AI to ask, and this kind of thing may be asked about on this device.
    func offersAskAbout(_ kind: AskSubject.Kind) -> Bool {
        state == .unlocked && brainAvailable && AskSubject.isOffered(kind, isChild: !vault.isAnAdultsPhone)
    }

    func thisOne(_ event: FamilyEvent) -> AskSubject {
        .event(event, onlyMe: vault.onlyMe, sharedWithOthers: vault.sharedWithOthers, now: Date(), calendar: .current)
    }

    func thisOne(_ reminder: FamilyReminder) -> AskSubject {
        .reminder(reminder, onlyMe: vault.onlyMe, sharedWithOthers: vault.sharedWithOthers, calendar: .current)
    }

    func thisOne(_ dish: Dish, at slot: MealSlot, on day: String) -> AskSubject {
        .meal(dish, at: slot, on: day, book: vault.meals, profiles: vault.profiles, calendar: .current)
    }

    /// The thing as it stands now, since an answer may have moved it or a setting made it Only me while the chip was on.
    /// - Parameter reads: looks in the calendar as well, for an event outside the week Inglenook holds.
    func freshSubject(_ subject: AskSubject, reads: Bool = false) -> AskSubject {
        let id = subject.item.id
        switch subject.kind {
        case .event:
            if let event = events.first(where: { $0.id == id }) { return thisOne(event) }
            if reads, let start = subject.start, let event = eventOnDay(of: start, id: id) { return thisOne(event) }
        case .reminder:
            if let reminder = reminders.first(where: { $0.id == id }) { return thisOne(reminder) }
        case .fact:
            if let fact = vault.memory.first(where: { $0.id.uuidString == id }) { return .fact(fact, onlyMe: vault.onlyMe) }
        case .recipe, .meal, .shopping, .collectionItem, .aim:
            break
        }
        return subject.marked(vault.onlyMe, vault.sharedWithOthers)
    }

    /// Read whole from its own day, with its notes. One that has moved is looked for where it is now.
    private func eventOnDay(of start: Date, id: String) -> FamilyEvent? {
        func found(on date: Date) -> FamilyEvent? {
            let day = Calendar.current.startOfDay(for: date)
            return events(from: day, to: Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day).first { $0.id == id }
        }
        return found(on: start) ?? eventToOpen(id: id).flatMap { found(on: $0.start) }
    }

    /// What this question is about, if it is about what the chip names. The turn keeps it, for asking again.
    /// - Parameter again: what it was about the first time, for a question asked again.
    func subject(for asked: String, again: AskSubject?, exchange id: Exchange.ID) -> AskSubject? {
        guard state == .unlocked, let held = again ?? askSubject else { return nil }
        if again == nil {
            guard held.isMeant(by: asked, isFirst: askSubjectIsNew, others: titlesBeside(held.kind)) else { return nil }
            askSubjectIsNew = false
        }
        let about = freshSubject(held, reads: true)
        editExchange(id) { $0.subject = about }
        return about
    }

    /// Other things of the same kind, which a question may name instead.
    private func titlesBeside(_ kind: AskSubject.Kind) -> [String] {
        switch kind {
        case .event: events.map(\.title)
        case .reminder: reminders.map(\.title)
        case .recipe, .meal: vault.meals.recipes.map(\.title)
        case .fact, .shopping, .collectionItem, .aim: []
        }
    }

    /// The brain to ask about it: the one chosen, or Apple's on this device for what stays here, as the line under the chip
    /// says. Nil when neither may be told, and then the turn says so and nothing is sent.
    func settleSubject(_ about: AskSubject, for settings: BrainSettings, exchange id: Exchange.ID, spoken: Bool) -> BrainSettings? {
        switch about.standing(for: settings.kind, policy: vault.policy) {
        case .all, .titleOnly:
            return settings
        case .hereOnly:
            guard canRun(.onDevice) else {
                sayNotTold(AskSubjectWords.needsApple, in: id, spoken: spoken)
                return nil
            }
            editExchange(id) { $0.brain = .onDevice }
            return .onDevice
        case .hidden:
            sayNotTold(AskSubjectWords.notTold(about.kind, brain: settings.kind), in: id, spoken: spoken)
            // It hasn't been asked yet, so the next question is still the first.
            askSubjectIsNew = askSubject != nil
            return nil
        }
    }

    private func sayNotTold(_ words: String, in id: Exchange.ID, spoken: Bool) {
        answer(id, reply: words, web: nil, plainly: true)
        if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice, plainly: true) }
    }

    /// What a turn that told nobody was about, while it is the last, for the ways on under it.
    func subjectNotTold(in exchange: Exchange) -> AskSubject? {
        guard exchange.plainly, exchange.id == exchanges.last?.id, let subject = exchange.subject, let brain = exchange.brain,
              subject.standing(for: brain.kind, policy: vault.policy) == .hidden else { return nil }
        return subject
    }

    /// Whether Apple's AI on this device could be asked instead.
    func mayAskHere(about subject: AskSubject, insteadOf brain: BrainSettings?) -> Bool {
        brain?.kind != .onDevice && canRun(.onDevice) && subject.standing(for: .onDevice, policy: vault.policy) == .all
    }
}
