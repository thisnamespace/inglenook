#if DEBUG
import EventKit
import Foundation
import InglenookCore

/// An invented family that stays on a test simulator, so each new build opens what an older one wrote.
/// "-InglenookTestHousehold <folder of statements>" fills an empty Inglenook once, after its first unlock:
/// real events and reminders in the simulator's own Calendar and Reminders, and everything `BoardSeed` has in
/// the real, sealed vault. A vault that already has something in it is never touched, and it runs in a
/// simulator only, so no build on a phone can do it (rule 7). Run it with `scripts/test-household.sh`.
///
/// "-InglenookSaveHousehold <file>" writes that family's vault as plain JSON, for `Tests/Household/Vaults`.
/// It refuses any vault but this invented one.
enum TestHousehold {
    static let people = ["Sam", "Ella", "Percy"]

    static var statements: URL? { path(after: "-InglenookTestHousehold") }
    static var savesTo: URL? { path(after: "-InglenookSaveHousehold") }

    private static func path(after flag: String) -> URL? {
        #if targetEnvironment(simulator)
        let arguments = ProcessInfo.processInfo.arguments
        guard let at = arguments.firstIndex(of: flag), at + 1 < arguments.count else { return nil }
        return URL(fileURLWithPath: arguments[at + 1])
        #else
        return nil
        #endif
    }

    /// Nothing entered yet: no one but the "Me" every vault starts with, and none of what this adds.
    static func isEmpty(_ vault: Vault) -> Bool {
        vault.profiles.people.count <= 1 && vault.due.isEmpty && vault.collections == .empty && vault.gifts == .empty && vault.meals == .empty
    }

    // MARK: Calendar and Reminders

    /// Adds the family's calendars and lists with what is in them. Returns the identifier iOS gave each, by the
    /// one `BoardSeed` uses for it.
    @MainActor
    static func addToDevice(_ sources: DeviceSources, now: Date) throws -> [String: String] {
        let store = sources.store, calendar = Calendar.current
        var ids: [String: String] = [:]
        func made(_ title: String, _ type: EKEntityType) throws -> EKCalendar {
            let usual = type == .event ? store.defaultCalendarForNewEvents?.source : store.defaultCalendarForNewReminders()?.source
            guard let source = store.sources.first(where: { $0.sourceType == .local }) ?? usual else { throw CocoaError(.fileNoSuchFile) }
            let new = EKCalendar(for: type, eventStore: store)
            new.title = title
            new.source = source
            try store.saveCalendar(new, commit: true)
            return new
        }

        let today = calendar.startOfDay(for: now)
        var calendars: [String: EKCalendar] = [:]
        for name in people + ["Home"] { calendars[name] = try made(name, .event) }
        for name in people { ids["calendar-\(name)"] = calendars[name]?.calendarIdentifier }
        // Title, whose, days from today, hour (nil for all day), minutes, weeks between, place.
        let events: [(String, String, Int, Int?, Int, Int?, String?)] = [
            ("Swimming lesson", "Percy", 0, 16, 60, 1, "Leisure centre"), ("Dentist", "Sam", 0, 17, 30, nil, "High Street"),
            ("Call the plumber", "Sam", 0, 17, 30, nil, nil), ("Choir practice", "Ella", 0, 19, 90, 1, "Village hall"),
            ("Recycling goes out", "Home", 1, nil, 0, 2, nil), ("Park run", "Ella", 1, 9, 60, 1, nil),
            ("Robin's party", "Percy", 1, 14, 120, nil, "Soft play"), ("Farmers' market", "Home", 3, nil, 0, nil, nil),
            ("Parents' evening", "Home", 5, 18, 60, nil, "School"), ("Film night", "Home", 8, 19, 120, nil, nil),
            ("Gran to stay", "Home", 12, nil, 0, nil, nil), ("Percy's birthday", "Percy", 20, nil, 0, nil, nil)
        ]
        for (title, who, days, hour, minutes, weeks, place) in events {
            let event = EKEvent(eventStore: store)
            let day = calendar.date(byAdding: .day, value: days, to: today) ?? today
            event.title = title
            event.location = place
            event.calendar = calendars[who]
            event.isAllDay = hour == nil
            event.startDate = hour.flatMap { calendar.date(bySettingHour: $0, minute: 0, second: 0, of: day) } ?? day
            event.endDate = event.startDate.addingTimeInterval(TimeInterval(minutes * 60))
            if let weeks { event.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: .weekly, interval: weeks, end: nil)) }
            try store.save(event, span: .futureEvents, commit: false)
        }
        try store.commit()

        var lists: [String: EKCalendar] = [:]
        for seeded in BoardSeed.reminders(now: now, withBills: true) {
            if lists[seeded.listTitle] == nil { lists[seeded.listTitle] = try made(seeded.listTitle, .reminder) }
            let reminder = EKReminder(eventStore: store)
            reminder.title = seeded.title
            reminder.calendar = lists[seeded.listTitle]
            reminder.dueDateComponents = seeded.due.map { calendar.dateComponents([.year, .month, .day], from: $0) }
            if reminder.dueDateComponents != nil, let rule = DeviceSources.rule(for: seeded.repeats) { reminder.addRecurrenceRule(rule) }
            try store.save(reminder, commit: true)
            // A bill's note is kept under `FamilyReminder.noteKey`, a star under the reminder's own identifier.
            ids[seeded.id] = seeded.listID == "seed-bills" ? reminder.calendarItemExternalIdentifier ?? reminder.calendarItemIdentifier
                : reminder.calendarItemIdentifier
        }
        for name in people { ids["list-\(name)"] = lists[name]?.calendarIdentifier }
        return ids
    }

    // MARK: The vault

    /// The family in the vault, with what `BoardSeed` calls each reminder changed to what iOS calls it.
    @MainActor
    static func filled(_ fresh: Vault, ids: [String: String], statements folder: URL, now: Date) async throws -> Vault {
        var vault = BoardSeed.vault(fresh, now: now, withEverything: true)
        vault = StickerSeed.vault(vault, now: now)
        if let sam = vault.profiles.people.first(where: { $0.name == people[0] }) { vault.chooseOwner(sam.id) }
        vault.policy.set(Grant(access: .readWrite), for: .calendar)
        vault.policy.set(Grant(access: .readWrite), for: .reminders)

        var text = String(decoding: try JSONEncoder().encode(vault), as: UTF8.self)
        for (seeded, real) in ids where seeded.hasPrefix("seed-") { text = text.replacingOccurrences(of: seeded, with: real) }
        vault = try JSONDecoder().decode(Vault.self, from: Data(text.utf8))
        vault.personTags = [:]
        for name in people {
            for key in ["calendar-\(name)", "list-\(name)"] { if let id = ids[key] { vault.personTags[id] = name } }
        }

        // The plan and dinner, without its Health sources: switching those on asks iOS, and is done by hand.
        vault = AppModel.seededWithHealthPlan(vault)
        for id in [ConnectorID.healthActivity, .healthWeight, .healthSteps] { vault.policy.set(Grant(access: .off), for: id) }

        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { ["csv", "pdf"].contains($0.pathExtension) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        // "Joint account November.csv" is Joint account's.
        func account(_ file: URL) -> String { file.deletingPathExtension().lastPathComponent.split(separator: " ").dropLast().joined(separator: " ") }
        let accounts = Array(Set(files.map(account)))
        for file in files {
            let statement = try await StatementView.statement(from: Data(contentsOf: file), isPDF: file.pathExtension == "pdf")
            try vault.moneyMonths.keep(statement, as: account(file), beside: accounts)
        }
        vault.moneyMonths.setBudget(40_000, for: .groceries)
        vault.moneyMonths.setBudget(6_000, for: .eatingOut)
        vault.app.welcomeSeen = true
        return vault
    }

    /// The vault as plain JSON, only when it is this family's: never anyone's real one.
    static func save(_ vault: Vault, to file: URL) throws {
        guard Set(people).isSubset(of: vault.profiles.people.map(\.name)), vault.collections.collections.contains(where: { $0.name == "Bug stickers" }),
              BrainKind.allCases.allSatisfy({ vault.ownBrainKey(for: $0) == nil }) else { throw CocoaError(.fileWriteNoPermission) }
        // No key goes into the repository, even a throwaway one: the pictures' key, the money lock's PIN
        // check, a device's private key in the family and own-device zones, and a Home Assistant token.
        var kept = vault
        kept.pictureKey = nil
        kept.moneyLock = nil
        kept.family = nil
        kept.ownDevices = nil
        kept.homeAssistantToken = ""
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(kept).write(to: file, options: .atomic)
        BackupExclusion.exclude(file)
    }
}

extension AppModel {
    /// After an unlock: fills an empty Inglenook, or saves the family it was filled with, when asked to.
    func fillTestHouseholdIfAsked() async {
        guard !isUITest, state == .unlocked else { return }
        let mark = openMark, now = Date()
        do {
            if let folder = TestHousehold.statements {
                if TestHousehold.isEmpty(vault) {
                    guard await sources.requestAccess(for: .calendar), await sources.requestAccess(for: .reminders) else {
                        return print("Inglenook test household: allow Calendars and Reminders first")
                    }
                    guard stillOpen(mark) else { return }
                    let ids = try TestHousehold.addToDevice(sources, now: now)
                    let filled = try await TestHousehold.filled(vault, ids: ids, statements: folder, now: now)
                    guard stillOpen(mark) else { return }
                    update { $0 = filled }
                    try saveDrawnPictures()
                    saveNow()
                    await refresh()
                    print("Inglenook test household: added")
                } else {
                    print("Inglenook test household: left alone, since there is something here already")
                }
            }
            if let file = TestHousehold.savesTo, stillOpen(mark) {
                try TestHousehold.save(vault, to: file)
                print("Inglenook test household: saved")
            }
        } catch {
            print("Inglenook test household: failed, \(error)")
        }
    }
}
#endif
