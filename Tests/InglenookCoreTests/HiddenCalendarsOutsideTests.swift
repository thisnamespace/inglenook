import Foundation
import Testing
@testable import InglenookCore

/// The calendars hidden in Inglenook, copied into the small file outside the vault so the widget,
/// Siri and the background nudges leave them out as Today does (rule 10; Michael, 26 Dec 2026).
/// Invented calendars only.
@Suite("Hidden calendars outside the lock")
struct HiddenCalendarsOutsideTests {
    static let hidden = ["ukholidays": "publicholidays", "bankholidays": "publicholidays"]

    static func vault(level: BriefingLevel = .summary, calendars: Bool = true) -> Vault {
        var vault = Vault.fresh
        vault.briefing = BriefingSettings(level: level)
        if calendars { vault.policy.set(Grant(access: .read), for: .calendar) }
        vault.hiddenCalendars.adopt(hidden)
        return vault
    }

    /// The file as the widget reads it: written, then read back.
    static func outside(_ vault: Vault) throws -> LockScreenSettings {
        try JSONDecoder().decode(LockScreenSettings.self, from: JSONEncoder().encode(vault.lockScreenSettings))
    }

    @Test(arguments: [BriefingLevel.summary, .details])
    func theFileHoldsTheHiddenCalendars(level: BriefingLevel) throws {
        let outside = try Self.outside(Self.vault(level: level))
        #expect(outside.hiddenCalendars == Self.hidden)
        #expect(outside.hidden == Self.hidden)
    }

    @Test func theFileHoldsIdentifiersOnlyNeverNamesOrEvents() throws {
        var vault = Self.vault()
        vault.personTags = ["ella-cal": "Ella"]
        let text = String(decoding: try JSONEncoder().encode(vault.lockScreenSettings), as: UTF8.self)
        #expect(text.contains("ukholidays"))
        // The calendars' titles are never read into it: there is nowhere to put them.
        #expect(!text.contains("Ukholidays"))
        #expect(!text.contains("Christmas"))
        #expect(!text.contains("Ella"))
    }

    @Test func theWidgetLeavesOutWhatTodayLeavesOut() throws {
        let vault = Self.vault()
        let events = SameEventTests.fourCalendars + [
            SameEventTests.holiday("Christmas", 12, 25, in: "bankholidays"),
            SameEventTests.holiday("St Andrew's Day", 11, 30, in: "ukholidays")
        ]
        let today = SameEvent.merge(events, hidden: vault.hiddenCalendars.hidden, calendar: SameEventTests.utc)
        let widget = SameEvent.merge(events, hidden: try Self.outside(vault).hidden, calendar: SameEventTests.utc)
        #expect(widget == today)
        // "Christmas" from a hidden calendar is covered by the kept one's "Christmas Day".
        #expect(!widget.contains { $0.title == "Christmas" })
        #expect(widget.contains { $0.title == "St Andrew's Day" })
    }

    @Test func showAgainAndUndoTakeACalendarOutOfTheFile() throws {
        var vault = Self.vault()
        vault.hiddenCalendars.showAgain("ukholidays")
        #expect(try Self.outside(vault).hiddenCalendars == ["bankholidays": "publicholidays"])
        vault.hiddenCalendars.undoNote()
        let outside = try Self.outside(vault)
        #expect(outside.hiddenCalendars == nil)
        #expect(outside.hidden.isEmpty)
    }

    @Test func calendarsOffOrTheBriefingOffEmptiesTheFile() {
        #expect(Self.vault(calendars: false).lockScreenSettings == .off)
        #expect(Self.vault(calendars: false).lockScreenSettings.hiddenCalendars == nil)
        #expect(Self.vault(level: .off).lockScreenSettings.hiddenCalendars == nil)
    }

    @Test func anEraseLeavesNoneOutside() {
        // An erase puts the vault back to fresh and writes the file from it.
        #expect(Vault.fresh.lockScreenSettings.hiddenCalendars == nil)
    }

    @Test func aFileWrittenBeforeHiddenCalendarsStillLoads() throws {
        let old = #"{"level":"summary","hour":7,"minute":0,"personTags":{}}"#
        let settings = try JSONDecoder().decode(LockScreenSettings.self, from: Data(old.utf8))
        #expect(settings.level == .summary)
        #expect(settings.hidden.isEmpty)
    }
}
