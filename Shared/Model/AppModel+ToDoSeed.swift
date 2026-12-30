#if DEBUG
import Foundation
import InglenookCore

extension AppModel {
    /// True when a UI test or a screenshot asked for To do with something on it: "-InglenookSeedToDo".
    static var seedsToDo: Bool { ProcessInfo.processInfo.arguments.contains("-InglenookSeedToDo") }

    /// For looking at To do's grouping, which needs reminders in several lists and the simulator
    /// has none: Reminders set to read and write in the throwaway vault a UI test runs with, and
    /// the grouping named after "-InglenookToDoGrouping" (dueDate, person or list), since a
    /// screenshot can't tap the menu. Nothing here touches the device's Reminders.
    static func seededForToDo(_ fresh: Vault) -> Vault {
        var vault = fresh
        var grant = vault.policy.grant(for: .reminders)
        grant.access = .readWrite
        vault.policy.set(grant, for: .reminders)
        vault.personTags = ["seed-sam": "Sam", "seed-ella": "Ella", "seed-percy": "Percy"]
        let arguments = ProcessInfo.processInfo.arguments
        if let flag = arguments.firstIndex(of: "-InglenookToDoGrouping"), flag + 1 < arguments.count,
           let grouping = ToDoGrouping(rawValue: arguments[flag + 1]) {
            vault.app.toDoGrouping = grouping
        }
        return vault
    }

    /// "-InglenookOwner Ella" marks that profile as you on this device, as Settings, People and invites, You are
    /// does, adding the profile if the throwaway vault has none of that name. For a screenshot of
    /// To do's Show menu with Me in it.
    static func seededOwner(_ fresh: Vault) -> Vault {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "-InglenookOwner"), flag + 1 < arguments.count else { return fresh }
        let name = arguments[flag + 1]
        var vault = fresh
        if let profile = vault.profiles.people.first(where: { $0.name.lowercased() == name.lowercased() }) {
            vault.chooseOwner(profile.id)
        } else {
            let profile = FamilyProfile(name: name, stage: .adult, createdAt: Date())
            vault.profiles.people.append(profile)
            vault.chooseOwner(profile.id)
        }
        return vault
    }

    /// The lists the reminder form offers, in place of the device's: the ones the seeded reminders are in.
    static var seededLists: [DeviceSources.CalendarInfo] {
        [.init(id: "seed-ella", title: "Ella's jobs", account: "Seed"),
         .init(id: "seed-family", title: "House jobs", account: "Seed"),
         .init(id: "seed-percy", title: "Percy's jobs", account: "Seed"),
         .init(id: "seed-sam", title: "Sam's jobs", account: "Seed")]
    }

    /// Invented reminders (rule 7) in four lists, three of them tagged with a family member and one that is no one's, with
    /// dates either side of `now` so every section has something in it.
    static func seededReminders(now: Date = Date(), calendar: Calendar = .current) -> [FamilyReminder] {
        let today = calendar.startOfDay(for: now)
        func day(_ offset: Int) -> Date? { calendar.date(byAdding: .day, value: offset, to: today) }
        func sams(_ id: String, _ title: String, due: Date? = nil, repeats: ReminderRepeat = .never) -> FamilyReminder {
            FamilyReminder(id: id, title: title, due: due, listID: "seed-sam", listTitle: "Sam's jobs", person: "Sam",
                           repeats: repeats)
        }
        func ellas(_ id: String, _ title: String, due: Date? = nil, repeats: ReminderRepeat = .never,
                   done: Date? = nil) -> FamilyReminder {
            FamilyReminder(id: id, title: title, due: due, listID: "seed-ella", listTitle: "Ella's jobs", person: "Ella",
                           repeats: repeats, isDone: done != nil, completed: done)
        }
        func family(_ id: String, _ title: String, due: Date? = nil, repeats: ReminderRepeat = .never) -> FamilyReminder {
            FamilyReminder(id: id, title: title, due: due, listID: "seed-family", listTitle: "House jobs", repeats: repeats)
        }
        return [
            sams("seed-1", "Book the dentist", due: day(-2)),
            sams("seed-2", "Hand in the swimming form for the summer term", due: day(0)),
            sams("seed-3", "Renew the passport", due: day(40)),
            ellas("seed-4", "Feed the cat", due: day(0), repeats: .daily),
            ellas("seed-5", "Practise the recorder", due: day(3), repeats: .weekly),
            ellas("seed-6", "Water the plants", due: day(0), done: now),
            FamilyReminder(id: "seed-7", title: "Tidy the bedroom", due: day(1), listID: "seed-percy", listTitle: "Percy's jobs",
                           person: "Percy", repeats: .weekly),
            family("seed-8", "Put the bins out", due: day(5), repeats: .weekly),
            family("seed-9", "Buy stamps"),
            family("seed-10", "Post the card", due: day(-1))
        ]
    }
}
#endif
