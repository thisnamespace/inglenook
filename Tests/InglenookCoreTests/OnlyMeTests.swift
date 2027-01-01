import Foundation
import Testing
@testable import InglenookCore

// Only me (Michael, 26 Dec 2026). Everything here is invented (rule 7).

@Suite("Only me")
struct OnlyMeTests {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    static func event(_ id: String, _ title: String, in calendar: String, from: Double = 0, hours: Double = 1) -> FamilyEvent {
        FamilyEvent(id: id, title: title, start: start.addingTimeInterval(from * 3600), end: start.addingTimeInterval((from + hours) * 3600),
                    calendarID: calendar, calendarTitle: calendar.capitalized)
    }

    static let book = OnlyMe(calendars: ["private"])

    @Test func aFactMarkedOnlyMeStaysOnTheDevice() {
        var vault = Vault()
        vault.memory = [MemoryItem(text: "Sam swims on Tuesdays", origin: .user), MemoryItem(text: "The bracelet is in the shed", origin: .user)]
        vault.onlyMe.set(OnlyMeMark(kind: .fact, itemID: vault.memory[1].contextItem.id))
        #expect(vault.memoryItems.map(\.onlyMe) == [false, true])
        #expect(vault.memoryForOthers.map(\.text) == ["Sam swims on Tuesdays"])
    }

    @Test func aPrivateCalendarsEventsAreLeftOutForOthers() {
        let events = [Self.event("1", "Swimming", in: "family"), Self.event("2", "Collect the bracelet", in: "private")]
        #expect(Self.book.forOthers(events).map(\.title) == ["Swimming"])
        #expect(Self.book.isPrivate(events[1]))
        #expect(OnlyMe.none.forOthers(events) == events)
    }

    @Test func anEventAlsoInASharedCalendarStaysWithoutItsPrivateCopy() throws {
        var both = Self.event("1", "Dinner", in: "private")
        both.copies = [CalendarCopy(id: "1", calendarID: "private", calendarTitle: "Private"),
                       CalendarCopy(id: "2", calendarID: "family", calendarTitle: "Family")]
        #expect(!Self.book.isPrivate(both))
        let shown = try #require(Self.book.forOthers([both]).first)
        #expect(shown.calendarID == "family" && shown.id == "2")
        #expect(!shown.inCalendars.contains { $0.calendarID == "private" })
    }

    @Test func aPrivateListsRemindersAreLeftOut() {
        let reminders = [FamilyReminder(id: "a", title: "Bins", listID: "home"), FamilyReminder(id: "b", title: "Wrap the bike", listID: "private")]
        #expect(Self.book.forOthers(reminders).map(\.id) == ["a"])
    }

    @Test func noBrainOffThisDeviceSeesIt() {
        var policy = AccessPolicy()
        policy.set(Grant(access: .read, cloudVisibility: .full), for: .calendar)
        var item = Self.event("2", "Collect the bracelet", in: "private").contextItem()
        item.onlyMe = true
        for kind in BrainKind.allCases {
            let shown = ContextGate.filter([item], policy: policy, brain: kind)
            #expect(shown.isEmpty == kind.leavesDevice, "\(kind)")
        }
    }

    @Test func outsideTheLockHoldsIdentifiersOnlyAndNoTag() throws {
        var vault = Vault()
        vault.policy.set(Grant(access: .read), for: .calendar)
        vault.briefing = BriefingSettings(level: .details, hour: 7, minute: 0)
        vault.personTags = ["private": "Alex", "family": "Sam"]
        vault.onlyMe = Self.book
        let outside = vault.lockScreenSettings
        #expect(outside.onlyMe == ["private"])
        #expect(outside.personTags == ["family": "Sam"])
        let back = try JSONDecoder().decode(LockScreenSettings.self, from: JSONEncoder().encode(outside))
        #expect(back.onlyMe == ["private"])
        vault.briefing = BriefingSettings(level: .off, hour: 7, minute: 0)
        #expect(vault.lockScreenSettings.privateCalendars == nil)
    }

    @Test func busySaysTheTimeAndNothingElse() throws {
        let events = [Self.event("1", "Collect the bracelet", in: "private"), Self.event("2", "Florist", in: "private", from: 0.5),
                      Self.event("3", "Swimming", in: "family", from: 5)]
        #expect(Self.book.busy(events) == [BusyTime(start: Self.start, end: Self.start.addingTimeInterval(1.5 * 3600))])
        let sent = try #require(String(data: JSONEncoder().encode(Self.book.busy(events)), encoding: .utf8))
        #expect(!sent.contains("bracelet") && !sent.lowercased().contains("private"))
        var off = Self.book
        off.showsBusy = false
        #expect(off.busy(events).isEmpty)
    }

    @Test func aMarkHoldsForEveryoneOrForOnePerson() {
        let one = UUID(), other = UUID()
        var book = OnlyMe.none
        book.set(OnlyMeMark(kind: .outing, itemID: "a"))
        book.set(OnlyMeMark(kind: .outing, itemID: "b", hiddenFrom: one))
        #expect(!book.maySend(.outing, "a", to: one) && !book.maySend(.outing, "a", to: other))
        #expect(!book.maySend(.outing, "b", to: one) && book.maySend(.outing, "b", to: other))
        #expect(book.maySend(.outing, "c", to: one))
        book.clear(.outing, "a")
        #expect(book.maySend(.outing, "a", to: one))
    }

    @Test func aDatePassingAsksAndNeverShares() {
        let adult = UUID()
        var book = OnlyMe.none
        book.set(OnlyMeMark(kind: .outing, itemID: "a", askAfter: Self.start))
        #expect(book.toAskAbout(now: Self.start.addingTimeInterval(-60)).isEmpty)
        #expect(book.toAskAbout(now: Self.start.addingTimeInterval(60)).map(\.itemID) == ["a"])
        #expect(!book.maySend(.outing, "a", to: adult))
    }

    @Test func aMarkRefusesEverySharedKind() {
        for content in FamilyRules.Content.allCases {
            #expect(FamilyRules.mayShare(content, by: .user, onlyMe: true) != .allowed, "\(content)")
        }
    }

    @Test func itIsKeptInTheVaultAndAnOlderVaultOpens() throws {
        var vault = Vault()
        vault.onlyMe = Self.book
        vault.onlyMe.set(OnlyMeMark(kind: .outing, itemID: "a", markedAt: Self.start))
        #expect(try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault)).onlyMe == vault.onlyMe)
        var old = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(vault)) as? [String: Any])
        old["onlyMe"] = nil
        #expect(try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: old)).onlyMe == .none)
    }

    @Test func aCalendarGoneFromTheDeviceIsForgottenButNotWhenNothingCouldBeRead() {
        var book = OnlyMe(calendars: ["private", "gone"]), seen = SeenHere.nothing
        book.keepOnly(calendarIDs: ["private", "gone", "family"], seen: &seen)
        book.keepOnly(calendarIDs: [], seen: &seen)
        #expect(book.calendars.count == 2)
        // One marked on another device, that this one has never had, stays marked.
        book.calendars.insert("elsewhere")
        book.keepOnly(calendarIDs: ["private", "family"], seen: &seen)
        #expect(book.calendars == ["private", "elsewhere"])
    }
}
