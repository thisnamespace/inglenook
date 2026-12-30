import Foundation
import InglenookCore

// "What shall we do on Saturday?" in the conversation, typed or said (Michael, 30 Dec 2026). With Days out on, it
// finds up to three whole days and says the best in two sentences, then "Shall I plan that one, or would you like
// to hear the next?". Plain code throughout: no brain sees the question, the places or who is going.
extension AppModel {
    /// Answers a question about a whole day, or something small, or what was said to the last offer. False for
    /// anything else, which goes on as before.
    func answerDayOut(_ text: String, exchange id: Exchange.ID, spoken: Bool) async -> Bool {
        #if DEBUG
        // A UI test's scripted brain is there to be asked.
        if isUITest, UITestBrain.mode == .scripted { return false }
        #endif
        let index = exchanges.firstIndex { $0.id == id } ?? 0
        if index > 0, dayOuts.turn == exchanges[index - 1].id, let reply = DayOutReply.read(text) {
            await take(reply, in: id, spoken: spoken)
            return true
        }
        let now = Date(), calendar = Calendar.current, people = vault.profiles.people
        guard let question = DayOutQuestion.read(text, people: people, now: now, calendar: calendar) else { return false }
        let going = whoCanGo(question.time)
        // Everyone is busy: what `FreeTimeAnswer` says still holds.
        guard people.isEmpty || !going.isEmpty else { return false }
        if let size = question.size, size != .big {
            sayFirstSmall(size, going: going, start: question.time.start, end: question.time.end, in: id, spoken: spoken)
            return true
        }
        guard daysOutOn, question.isBig(calendar: calendar), !dayOuts.isLooking else { return false }
        let isPrivate = privateChat != nil
        await planDaysOut(OutingPlan(going: going, start: question.time.start, end: question.time.end, travel: vault.profiles.travel,
                                     budget: dayOutBudget, weather: weather(on: question.time.start)))
        guard state == .unlocked else { return true }
        // The conversation it was asked in has ended meanwhile. What was found for a private one goes too.
        guard isHere(id) else {
            if isPrivate { dayOuts = DayOutSession(look: dayOuts.look + 1) }
            return true
        }
        dayOuts.isPrivate = isPrivate
        if let problem = dayOuts.problem {
            tellDayOut(problem, in: id, spoken: spoken)
        } else if let first = dayOuts.days.first {
            offerDay(first, at: 0, in: id, spoken: spoken)
        } else {
            tellDayOut(DayOutWords.nothing, in: id, spoken: spoken)
        }
        return true
    }

    /// The people named, or everyone the calendar shows as free. With Calendars off, everyone.
    private func whoCanGo(_ time: FreeTimeQuestion) -> [FamilyProfile] {
        let asked = vault.profiles.people.filter { time.who.isEmpty || time.who.contains($0.id) }
        // Named in the question, so the calendar doesn't pick them.
        guard time.who.isEmpty, vault.policy.allows(.read, on: .calendar), !systemRefusesCalendars else { return asked }
        let free = Set(OutingScorer.free(asked, events: events(from: time.start, to: time.end), from: time.start, to: time.end))
        return asked.filter { free.contains($0.id) }
    }

    /// With something typed under "Keep it under", kinds that are usually free come up a little.
    var dayOutBudget: Budget {
        let budget = vault.profiles.budget
        return budget == .any && vault.outings.wishes.keepUnderPence != nil ? .low : budget
    }

    private func offerDay(_ day: DayOut, at place: Int, in id: Exchange.ID, spoken: Bool) {
        dayOuts.turn = id
        dayOuts.place = place
        let isLast = place > 0 && place == dayOuts.days.count - 1
        let ask = isLast ? DayOutWords.askLast : dayOuts.days.count == 1 ? "Shall I plan it?" : DayOutWords.ask
        tellDayOut(DayOutWords.spoken(day, calendar: .current) + " " + ask, in: id, spoken: spoken)
    }

    private func take(_ reply: DayOutReply, in id: Exchange.ID, spoken: Bool) async {
        switch reply {
        case .plan:
            if let small = dayOuts.small.indices.contains(dayOuts.place) ? dayOuts.small[dayOuts.place] : nil {
                dayOuts.turn = nil
                tellDayOut("Lovely. " + (small.need.isEmpty ? "Nothing to get ready." : "You need: \(small.need.joined(separator: ", "))."), in: id, spoken: spoken)
            } else if dayOuts.days.indices.contains(dayOuts.place) {
                let said = goWith(dayOuts.days[dayOuts.place], inCalendar: false)
                // Still its turn, so the button that puts it in the calendar is under this.
                dayOuts.turn = id
                tellDayOut(said + (canWriteCalendar ? " To put it in the calendar, tap Add to the calendar." : ""), in: id, spoken: spoken)
            } else {
                tellDayOut(DayOutWords.nothing, in: id, spoken: spoken)
            }
        case .next:
            if !dayOuts.small.isEmpty {
                let next = dayOuts.place + 1
                if dayOuts.small.indices.contains(next) {
                    offerSmall(at: next, in: id, spoken: spoken)
                } else if let plan = dayOuts.plan {
                    sayFirstSmall(dayOuts.size, going: plan.going, start: plan.start, end: plan.end, in: id, spoken: spoken)
                }
            } else if dayOuts.days.indices.contains(dayOuts.place + 1) {
                offerDay(dayOuts.days[dayOuts.place + 1], at: dayOuts.place + 1, in: id, spoken: spoken)
            } else {
                // The offer stands, so "plan it" and "something smaller" still answer it.
                dayOuts.turn = id
                tellDayOut("That was the last one. Say something smaller for ideas close by, or open Days out to change how far.", in: id, spoken: spoken)
            }
        case .smaller:
            let plan = dayOuts.plan
            sayFirstSmall(.nearby, going: plan?.going ?? vault.profiles.people, start: plan?.start ?? Date(),
                          end: plan?.end ?? Date().addingTimeInterval(2 * 3600), in: id, spoken: spoken)
        case .stop:
            dayOuts.turn = nil
            tellDayOut("OK.", in: id, spoken: spoken)
        }
    }

    private func sayFirstSmall(_ size: DayOutSize, going: [FamilyProfile], start: Date, end: Date, in id: Exchange.ID, spoken: Bool) {
        findSomethingSmall(size, going: going, start: start, end: end)
        // Too wet or cold for outside: home it is.
        if dayOuts.small.isEmpty, size != .home { findSomethingSmall(.home, going: going, start: start, end: end) }
        dayOuts.isPrivate = privateChat != nil
        guard !dayOuts.small.isEmpty else { return tellDayOut("Nothing I know of fits that. Try a longer time.", in: id, spoken: spoken) }
        offerSmall(at: 0, in: id, spoken: spoken)
    }

    private func offerSmall(at place: Int, in id: Exchange.ID, spoken: Bool) {
        dayOuts.turn = id
        dayOuts.place = place
        tellDayOut(dayOuts.small[place].spoken + " Shall we do that, or would you like another?", in: id, spoken: spoken)
    }

    /// Inglenook's own words, never history for a brain: no brain is told about a day out.
    private func tellDayOut(_ words: String, in id: Exchange.ID, spoken: Bool) {
        answer(id, reply: words, web: nil, sentTo: dayOuts.askedApple ? ConnectorManifest.appleMapsDestination : nil, plainly: true)
        if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice) }
    }
}
