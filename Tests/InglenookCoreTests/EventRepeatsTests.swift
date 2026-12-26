import Foundation
import Testing
@testable import InglenookCore

/// Repeats, alerts and notes on the event form, repeats from a brain, and this one or this and
/// later ones. Invented events (rule 7).
@Suite("Event repeats, alerts and notes")
struct EventRepeatsTests {
    static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    static func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    static let start = date("2027-01-14T16:00:00Z")

    static func proposed(_ arguments: [String: String], updating: Bool = false) -> Result<EventRepeat?, EventRepeatRefusal> {
        EventRepeat.proposed(arguments, start: start, updating: updating, calendar: utc)
    }

    // MARK: From a brain

    @Test func takesTheFiveWordsAndNothingElse() throws {
        for (word, kind) in [("daily", ReminderRepeat.daily), ("Weekly", .weekly), (" fortnightly ", .fortnightly),
                             ("monthly", .monthly), ("yearly", .yearly)] {
            #expect(try Self.proposed(["repeats": word]).get() == EventRepeat(kind))
        }
        #expect(try Self.proposed([:]).get() == nil)
    }

    @Test func refusesARepeatItDoesNotOfferRatherThanGuessing() {
        for word in ["biweekly", "every other Tuesday", "weekdays", "hourly", "every 3 weeks", "never"] {
            guard case .failure(let refusal) = Self.proposed(["repeats": word]) else {
                Issue.record("\(word) was taken")
                continue
            }
            #expect(refusal.message.contains("daily, weekly, fortnightly, monthly or yearly"))
        }
    }

    @Test func aChangeMayStopItRepeating() throws {
        #expect(try Self.proposed(["repeats": "never"], updating: true).get() == .never)
        guard case .failure = Self.proposed(["repeats": "never", "repeatsUntil": "2027-03-01"], updating: true) else {
            Issue.record("An end day with never was taken")
            return
        }
    }

    @Test func readsAnEndDayWrittenAsADateOnly() throws {
        let made = try #require(try Self.proposed(["repeats": "weekly", "repeatsUntil": "2027-03-25"]).get())
        #expect(made.until == Self.date("2027-03-25T00:00:00Z"))
        #expect(made.endMoment(calendar: Self.utc) == Self.date("2027-03-25T23:59:59Z"))
        for bad in ["25/03/2027", "2027-3-25", "next month", "2027-02-30", "2027-03-25T10:00:00"] {
            guard case .failure = Self.proposed(["repeats": "weekly", "repeatsUntil": bad]) else {
                Issue.record("\(bad) was taken")
                continue
            }
        }
    }

    @Test func refusesAnEndBeforeTheStartOrWithNoRepeat() {
        guard case .failure = Self.proposed(["repeats": "weekly", "repeatsUntil": "2027-01-01"]) else {
            Issue.record("An end before the start was taken")
            return
        }
        guard case .failure = Self.proposed(["repeatsUntil": "2027-03-01"]) else {
            Issue.record("An end with no repeat was taken")
            return
        }
    }

    @Test func saysHowItRepeats() {
        #expect(EventRepeat(.fortnightly).sentence(calendar: Self.utc) == "every 2 weeks")
        #expect(EventRepeat(.weekly, until: Self.date("2027-06-30T00:00:00Z")).label(calendar: Self.utc)
                == "Every week until 30 June 2027")
        #expect(EventRepeat(.never, until: Self.start).until == nil)
    }

    @Test func everyBrainIsToldTheRulesWhenItMayAddEvents() {
        let utc = TimeZone(identifier: "UTC")!
        var policy = AccessPolicy()
        policy.set(Grant(access: .read), for: .calendar)
        #expect(!PromptBuilder.system(policy: policy, people: [], now: Self.start, timeZone: utc).contains(EventRepeat.rules))
        policy.set(Grant(access: .readWrite), for: .calendar)
        let prompt = PromptBuilder.system(policy: policy, people: [], now: Self.start, timeZone: utc)
        #expect(prompt.contains(EventRepeat.rules))
        #expect(prompt.contains("repeatsUntil"))
        #expect(PromptBuilder.system(policy: policy, people: [], now: Self.start, timeZone: utc, guided: true)
            .contains(EventRepeat.rules))
        // AI apps on the Mac read the same rules in the propose tool's description.
        let propose = MCPHandler.tools.first { $0["name"] as? String == "inglenook_propose_action" }
        #expect((propose?["description"] as? String)?.contains("weekdays only") == true)
    }

    @Test func createAndUpdateDeclareTheRepeatArguments() {
        for id in ["calendar.create", "calendar.update"] {
            let arguments = ToolDescriptor.descriptor(id)?.arguments ?? [:]
            #expect(arguments[EventRepeat.argument] != nil)
            #expect(arguments[EventRepeat.untilArgument] != nil)
        }
    }

    // MARK: This one, or this and later ones

    @Test func aOneOffHasOnlyItself() {
        #expect(EventSpan.choices(repeats: false, changesRepeat: true) == [.thisEvent])
        #expect(EventSpan.choices(repeats: true, changesRepeat: false) == [.thisEvent, .futureEvents])
        #expect(EventSpan.choices(repeats: true, changesRepeat: true) == [.futureEvents])
    }

    @Test func aWaitingChangeToHowItRepeatsIsForThisAndLaterOnly() {
        let retime = ProposedAction(tool: "calendar.update", arguments: ["eventID": "e1#2027-01-14", "title": "Swim"])
        let repeatChange = ProposedAction(tool: "calendar.update", arguments: ["eventID": "e1#2027-01-14", "repeats": "monthly"])
        let delete = ProposedAction(tool: "calendar.delete", arguments: ["eventID": "e1#2027-01-14"])
        #expect(EventSpan.choices(for: retime, repeats: true) == [.thisEvent, .futureEvents])
        #expect(EventSpan.choices(for: repeatChange, repeats: true) == [.futureEvents])
        #expect(EventSpan.choices(for: delete, repeats: true) == [.thisEvent, .futureEvents])
        #expect(EventSpan.choices(for: delete, repeats: false) == [.thisEvent])
        #expect(EventSpan.choices(for: ProposedAction(tool: "reminders.update", arguments: [:]), repeats: true).isEmpty)
    }

    @Test func aBrainCannotChooseThisAndLaterItself() {
        let sent = ProposedAction(tool: "calendar.delete", arguments: ["eventID": "e1#2027-01-14", "span": "future"])
        let kept = sent.keepingDeclaredArguments
        #expect(EventSpan(arguments: kept.arguments) == .thisEvent)
        // The tap's choice replaces whatever was there.
        #expect(EventSpan(arguments: EventSpan.thisEvent.applied(to: sent).arguments) == .thisEvent)
        #expect(EventSpan(arguments: EventSpan.futureEvents.applied(to: kept).arguments) == .futureEvents)
    }

    @Test func aNewRepeatOnOneDayOfASeriesIsRefused() {
        #expect(EventSpan.refusal(span: .thisEvent, repeats: true, changesRepeat: true, title: "Swimming") != nil)
        #expect(EventSpan.refusal(span: .futureEvents, repeats: true, changesRepeat: true, title: "Swimming") == nil)
        #expect(EventSpan.refusal(span: .thisEvent, repeats: false, changesRepeat: true, title: "Swimming") == nil)
    }

    // MARK: Alerts

    @Test func alertsAreSaidInWords() {
        #expect(EventAlert(offset: -900).label(isAllDay: false) == "15 minutes before")
        #expect(EventAlert(offset: -3600).label(isAllDay: false) == "1 hour before")
        #expect(EventAlert(offset: -172_800).label(isAllDay: false) == "2 days before")
        #expect(EventAlert(offset: 0).label(isAllDay: false) == "At the start")
        #expect(EventAlert(offset: 9 * 3600).label(isAllDay: true) == "On the day at 09:00")
        #expect(EventAlert(offset: -15 * 3600).label(isAllDay: true) == "The day before at 09:00")
        #expect(EventAlert(offset: -159 * 3600).label(isAllDay: true) == "A week before at 09:00")
    }

    @Test func changingAlertsKeepsOnesAtASetTimeOrForAPlace() {
        let alarms = [ReminderAlarms.Alarm(offset: -900), ReminderAlarms.Alarm(date: Self.start),
                      ReminderAlarms.Alarm(), ReminderAlarms.Alarm(offset: -3600)]
        let plan = EventAlert.plan(alarms, to: [EventAlert(offset: -3600), EventAlert(offset: -86_400)])
        #expect(plan.remove == [0])
        #expect(plan.add == [EventAlert(offset: -86_400)])
        #expect(EventAlert.reading(alarms) == [EventAlert(offset: -900), EventAlert(offset: -3600)])
        // No alerts takes away only those set from the start.
        #expect(EventAlert.plan(alarms, to: []).remove == [0, 3])
    }

    // MARK: Writing only what changed

    let swim = EventDraft(title: "Swimming", start: start, end: start.addingTimeInterval(3600), location: "Leisure centre",
                          repeats: EventRepeat(.weekly), alerts: [EventAlert(offset: -900)], notes: "Bring goggles")

    @Test func aNewRepeatAlertOrNoteIsWrittenAndNothingElse() {
        var draft = swim
        draft.repeats = EventRepeat(.weekly, until: Self.date("2027-06-30T00:00:00Z"))
        var edit = EventEdit(draft, from: swim)
        #expect(edit.repeats == draft.repeats)
        #expect(edit.title == nil && edit.times == nil && edit.location == nil && edit.alerts == nil && edit.notes == nil)

        draft = swim
        draft.alerts = [EventAlert(offset: -900), EventAlert(offset: -3600)]
        edit = EventEdit(draft, from: swim)
        #expect(edit.alerts == draft.alerts)
        #expect(edit.repeats == nil)

        draft = swim
        draft.notes = "  "
        #expect(EventEdit(draft, from: swim).notes == "")
    }

    @Test func whatTheFormDidNotReadIsLeftAlone() {
        var draft = swim
        draft.repeats = nil
        draft.alerts = nil
        draft.notes = nil
        #expect(EventEdit(draft, from: swim).isEmpty)
        // The same alerts in the other order are no change.
        var first = swim
        first.alerts = [EventAlert(offset: -900), EventAlert(offset: -3600)]
        var second = swim
        second.alerts = [EventAlert(offset: -3600), EventAlert(offset: -900)]
        #expect(EventEdit(second, from: first).isEmpty)
    }

    @Test func aRuleItDoesNotOfferIsNeverWritten() {
        var opened = swim
        opened.repeats = EventRepeat(.other)
        var draft = opened
        draft.title = "Swimming club"
        let edit = EventEdit(draft, from: opened)
        #expect(edit.repeats == nil)
        #expect(edit.title == "Swimming club")
    }

    @Test func anEndBeforeTheStartCantBeSaved() {
        var draft = swim
        draft.repeats = EventRepeat(.weekly, until: Self.start.addingTimeInterval(-7 * 86_400))
        #expect(draft.problems.contains("It stops repeating before it starts."))
    }

    // MARK: Kept across a lock

    @Test func aKeptFormKeepsTheNewFields() throws {
        let kept = KeptEvent(existingID: "e1#2027-01-14T16:00:00Z", title: "Swimming", location: "", isAllDay: false,
                             start: Self.start, end: Self.start.addingTimeInterval(3600), person: nil, calendarID: "c1",
                             repeats: EventRepeat(.monthly, until: Self.date("2027-12-01T00:00:00Z")),
                             alerts: [EventAlert(offset: -1800)], notes: "Bring goggles")
        var vault = Vault()
        vault.keptPlace = KeptPlace(savedAt: Self.start, form: .event(kept))
        let back = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        guard case .event(let read)? = back.keptPlace?.form else {
            Issue.record("The form wasn't kept")
            return
        }
        #expect(read == kept)
        #expect(read.draft.repeats == kept.repeats)
        #expect(read.draft.alerts == kept.alerts)
        #expect(read.draft.notes == "Bring goggles")
    }

    @Test func aFormKeptBeforeTheNewFieldsLeavesThemAlone() throws {
        let old = #"{"existingID":"e1","title":"Swimming","location":"","isAllDay":false,"start":0,"end":3600,"calendarID":"c1"}"#
        let read = try JSONDecoder().decode(KeptEvent.self, from: Data(old.utf8))
        #expect(read.repeats == nil && read.alerts == nil && read.notes == nil)
        #expect(EventEdit(read.draft, from: swim).repeats == nil)
    }

    @Test func aChangedRepeatIsWorthKeepingAcrossALock() {
        let opened = KeptEvent(existingID: "e1", title: "Swimming", location: "", isAllDay: false, start: Self.start,
                               end: Self.start, person: nil, calendarID: "c1", repeats: .never, alerts: [], notes: "")
        var now = opened
        #expect(!now.isWorthKeeping(started: opened))
        now.repeats = EventRepeat(.weekly)
        #expect(now.isWorthKeeping(started: opened))
    }
}
