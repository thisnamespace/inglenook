import Foundation
import InglenookCore

/// The day heard and not read (`HeardPart`): from a tap on Home, the evening's notification or a Shortcut, and by
/// saying it. Plain code answers it, with no brain, from what everyone in the room may hear.
extension AppModel {
    /// Plays a part of the day. On an iPhone or an iPad with a brain to talk to it goes the way Talk does, so a word
    /// stops it; anywhere else it is read out, and the button under it stops it.
    func hear(_ part: HeardPart) {
        IntentInbox.shared.pendingHeard = part
        #if os(iOS)
        IntentInbox.shared.startTalking = true
        #else
        Task { await sayWhatWasAsked() }
        #endif
    }

    /// Takes up what was asked for, once, from whichever screen started listening.
    func sayWhatWasAsked() async {
        guard state == .unlocked, let part = IntentInbox.shared.pendingHeard else { return }
        IntentInbox.shared.pendingHeard = nil
        #if os(iOS)
        if HandsFreeCall.shared.isOn { return await HandsFreeCall.shared.say(part.phrase) }
        #endif
        await say(part.phrase, from: .talk, spoken: true)
    }

    /// Whether Home offers it now: only with the button switched on, and only in the morning.
    func offersMorning(now: Date = Date()) -> Bool {
        vault.daysThatMatter.morningButton && (5..<11).contains(Calendar.current.component(.hour, from: now))
    }

    /// Answers "Good morning" and "Tell me about tomorrow", said, typed or tapped. True when it was one. The morning may
    /// have headlines and a podcast after it (`AppModel+News.swift`).
    func answerHeard(_ text: String, exchange id: Exchange.ID) async -> Bool {
        guard let part = HeardPart.read(text, name: vault.app.assistantName) else { return false }
        let words = heardWords(part)
        if part == .morning {
            await sayMorning(words, in: id, staysHere: !wayMorning(now: Date()).isEmpty)
            return true
        }
        answer(id, reply: words, web: nil, plainly: true)
        AnswerSpeaker.shared.speak(words, voice: vault.voice)
        return true
    }

    func heardWords(_ part: HeardPart, now: Date = Date()) -> String {
        // Not read is not free.
        guard vault.policy.allows(.read, on: .calendar), !systemRefusesCalendars else { return BriefingBuilder.unreadableLine }
        switch part {
        case .morning:
            let dinner = meals.plan.meal(on: MealDay.stamp(now, calendar: .current), at: .dinner)?.dishes.first?.title
            return MorningTalk.words(.init(events: eventsForOthers, people: vault.profiles.people.map(\.name), facts: vault.memory,
                                           weather: weather(on: now), leaveBy: leaveByTimes, way: wayMorning(now: now), dinner: dinner), now: now, calendar: .current)
        case .tomorrow:
            return TomorrowLine.text(evening: now, events: eventsForOthers, level: .details, calendar: .current) ?? "Nothing on tomorrow."
        }
    }
}
