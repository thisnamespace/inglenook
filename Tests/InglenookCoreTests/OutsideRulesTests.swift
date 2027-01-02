import Foundation
import Testing
@testable import InglenookCore

/// What shows outside Inglenook follows iOS's own settings, and some things never go there at all
/// (Michael's decision, 26 Dec 2026). Invented people, events and codes (rule 7).
@Suite("Outside the lock")
struct OutsideRulesTests {
    static func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
    static let now = date("2027-01-14T06:00:00Z")

    // MARK: Never outside

    @Test func aTitleWithASecurityCodeIsNeverSaid() {
        #expect(NeverOutside.title("Your verification code is 482913") == NeverOutside.withheld)
        #expect(BriefingBuilder.short("Use this code to sign in: 7Q4-K9X") == NeverOutside.withheld)
        // An ordinary title is left as it is.
        #expect(NeverOutside.title("Swimming with Sam") == "Swimming with Sam")
        #expect(NeverOutside.title("Room 1204 parents' evening") == "Room 1204 parents' evening")
    }

    @Test func amountsOfMoneyAreTakenOut() {
        #expect(NeverOutside.title("Pay £250 deposit for the cottage") == "Pay deposit for the cottage")
        #expect(NeverOutside.title("School trip, $1,200.50") == "School trip")
        #expect(NeverOutside.title("Dinner money 50p") == "Dinner money")
        #expect(NeverOutside.title("Take £1,250, then the bus") == "Take, then the bus")
        #expect(NeverOutside.title("Send Ella 20 quid") == "Send Ella")
        #expect(NeverOutside.title("£40") == NeverOutside.withheld)
        // A time is not money.
        #expect(NeverOutside.title("Pick up at 5pm") == "Pick up at 5pm")
        #expect(NeverOutside.title("Pick up at 5 p.m.") == "Pick up at 5 p.m.")
        #expect(!NeverOutside.hasAmount("Year 6 play at 14:30"))
    }

    @Test func theBriefingNeverSaysAnAmountOrACode() {
        let start = Self.date("2027-01-14T09:00:00Z")
        let events = [
            FamilyEvent(id: "a", title: "Pay £300 for the climbing club", start: start, end: start.addingTimeInterval(3600),
                        calendarID: "c"),
            FamilyEvent(id: "b", title: "Your login code is 551204", start: start.addingTimeInterval(7200),
                        end: start.addingTimeInterval(10800), calendarID: "c")
        ]
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let briefing = BriefingBuilder.build(for: start, events: events, level: .details, calendar: calendar)
        let text = briefing?.body ?? ""
        #expect(!text.contains("£"))
        #expect(!text.contains("551204"))
        #expect(text.contains("Pay for the climbing club"))
    }

    @Test func theLockScreenFileHasNoPlaceForGiftsHealthOrAmounts() throws {
        var vault = Vault.fresh
        vault.policy.set(Grant(access: .read), for: .calendar)
        vault.briefing = BriefingSettings(level: .details)
        let added = vault.gifts.addPerson(named: "Ella")
        let person = try #require(added)
        vault.gifts.ideas.append(GiftIdea(personID: person.id, what: "Telescope with a red case"))
        var outside = vault.lockScreenSettings
        outside.bills = [LockScreenBill(day: Self.now, title: "Council tax")]
        let data = try JSONEncoder().encode(outside)
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("Telescope"))
        let keys = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any]).keys
        let allowed: Set<String> = ["level", "hour", "minute", "personTags", "remindersReadable", "clashNudges", "checkIns",
                                    "leaveBy", "weekCycle", "meals", "hiddenCalendars", "bills", "eventOwners",
                                    // When this phone goes quiet: times and switches (`EveningTests`).
                                    "evening",
                                    // Only while the Board is up on an iPad: times and switches (`DockedBoardTests`).
                                    "docked",
                                    // Only while Apple Watch is on: two switches and counts (`WatchTests`).
                                    "watch",
                                    // Only while the family's chat and its notice are on: a switch (`FamilyChatNoticeTests`).
                                    "familyChat",
                                    // What the morning message says besides the day, at the same level (`DailyMessageTests`).
                                    "morning"]
        #expect(Set(keys).isSubset(of: allowed))
        // A bill outside the lock is a day and a title: never an amount.
        let bill = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(outside.bills![0])) as? [String: Any])
        #expect(Set(bill.keys).isSubset(of: ["day", "title"]))
    }

    @Test func everyKindHasALabel() {
        #expect(NeverOutside.Kind.allCases.count == 10)
        #expect(NeverOutside.Kind.allCases.allSatisfy { !$0.label.isEmpty })
    }

    // MARK: Show Previews

    @Test func eachPlaceholderSaysOnlyWhatKindOfThingItIs() {
        for preview in NotificationPreview.allCases {
            #expect(!preview.placeholder.isEmpty)
            #expect(preview.placeholder.rangeOfCharacter(from: .decimalDigits) == nil)
            #expect(preview.category.hasPrefix("inglenook."))
        }
        // The check-ins' categories keep the names asks were scheduled with.
        #expect(NotificationPreview.checkIn.category == "inglenook.checkin")
        #expect(NotificationPreview.checkInRoutine.category == "inglenook.checkin.routine")
        #expect(Set(NotificationPreview.allCases.map(\.category)).count == NotificationPreview.allCases.count)
        for kind in NudgeKind.allCases { #expect(NotificationPreview(kind).rawValue == kind.rawValue) }
    }

    // MARK: The first notification's line

    @Test func theLineGoesOnTheFirstNotificationOnce() {
        let pending = [(id: "briefing-0", fire: Self.date("2027-01-14T07:00:00Z")),
                       (id: "checkin-abc-1", fire: Self.date("2027-01-14T06:30:00Z")),
                       (id: "someone-else", fire: Self.date("2027-01-14T06:10:00Z"))]
        let first = OutsideHint.carrier(pending, level: .summary, hintAt: nil, now: Self.now)
        #expect(first?.id == "checkin-abc-1")
        // At Titles, times and names there's nothing more to show.
        #expect(OutsideHint.carrier(pending, level: .details, hintAt: nil, now: Self.now) == nil)
        // Once the notification that carried it has come, never again.
        #expect(OutsideHint.carrier(pending, level: .summary, hintAt: Self.date("2027-01-14T05:00:00Z"), now: Self.now) == nil)
        // Still to come: placed again, as a reschedule may have replaced it.
        #expect(OutsideHint.carrier(pending, level: .summary, hintAt: Self.date("2027-01-14T06:30:00Z"), now: Self.now) != nil)
        #expect(OutsideHint.body("3 events") == "3 events\n" + OutsideHint.line)
        #expect(OutsideHint.body(OutsideHint.body("3 events")) == OutsideHint.body("3 events"))
    }

    // MARK: Who is it for?

    @Test func namesFromWhoIsItForGoOutsideAsTheLevelAllows() {
        let sam = FamilyProfile(name: "Sam", stage: .child)
        var vault = Vault.fresh
        vault.policy.set(Grant(access: .read), for: .calendar)
        vault.profiles = ProfileBook(people: [sam])
        vault.personTags = ["ellas": "Ella"]
        vault.eventOwners.set(sam.id, for: "swim#2027-01-14T16:00:00Z", wholeSeries: true)

        vault.briefing = BriefingSettings(level: .details)
        let details = vault.lockScreenSettings
        #expect(details.eventOwners == ["swim": "Sam"])
        #expect(WidgetPeople.choices(details) == ["Ella", "Sam"])
        let start = Self.date("2027-01-14T16:00:00Z")
        let read = details.withOwners([FamilyEvent(id: "swim#2027-01-14T16:00:00Z", title: "Swimming", start: start,
                                                   end: start.addingTimeInterval(3600), calendarID: "family")])
        #expect(read.map(\.person) == ["Sam"])

        // At counts the same opaque numbers as the calendars', never a name.
        vault.briefing = BriefingSettings(level: .summary)
        let counts = vault.lockScreenSettings
        #expect(counts.eventOwners == ["swim": "2"])
        #expect(counts.personTags == ["ellas": "1"])
        #expect(WidgetPeople.choices(counts).isEmpty)
    }
}
