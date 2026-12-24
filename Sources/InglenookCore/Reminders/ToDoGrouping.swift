import Foundation

/// How the To do screen sorts its reminders into sections. The choice is kept in the vault
/// (`AppSettings.toDoGrouping`); the reminders themselves are read live and never kept (rule 6).
public enum ToDoGrouping: String, Codable, Sendable, CaseIterable, Identifiable {
    case dueDate, person, list

    public var id: String { rawValue }

    /// What the choice is called in the Group by menu.
    public var label: String {
        switch self {
        case .dueDate: "Due date"
        case .person: "Person"
        case .list: "List"
        }
    }
}

/// One section of the To do screen, whichever way it is grouped.
public struct ToDoGroup: Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var items: [FamilyReminder]

    public init(id: String, title: String, items: [FamilyReminder]) {
        self.id = id
        self.title = title
        self.items = items
    }
}

extension ToDoBoardBuilder {
    /// The header for a list with no name of its own.
    public static let untitledList = "Untitled list"

    /// The board's reminders as the sections to show.
    ///
    /// By due date these are the board's own sections. By person or by list, what is still to do
    /// is sorted under whose it is or which list it is in, each section keeping the board's order:
    /// overdue first, then by date, then what has no date. What was ticked off today stays in a
    /// section of its own at the end, however the rest is grouped.
    ///
    /// - Parameter people: the family's names in the order to show them. Anyone else a list is
    ///   tagged with follows in alphabetical order, then `everyone` for lists tagged with no one.
    public static func groups(of board: ToDoBoard, by grouping: ToDoGrouping, people: [String] = []) -> [ToDoGroup] {
        if grouping == .dueDate {
            return board.sections.map { ToDoGroup(id: $0.kind.rawValue, title: $0.kind.title, items: $0.items) }
        }
        let open = board.sections.filter { $0.kind != .done }.flatMap(\.items)
        var groups = grouping == .person ? byPerson(open, people: people) : byList(open)
        let done = board.items(.done)
        if !done.isEmpty {
            groups.append(ToDoGroup(id: ToDoBoard.Kind.done.rawValue, title: ToDoBoard.Kind.done.title, items: done))
        }
        return groups
    }

    private static func byPerson(_ open: [FamilyReminder], people: [String]) -> [ToDoGroup] {
        var items: [String: [FamilyReminder]] = [:]
        var names: [String: String] = [:]
        var untagged: [FamilyReminder] = []
        for reminder in open {
            guard let person = reminder.person else {
                untagged.append(reminder)
                continue
            }
            let key = person.lowercased()
            items[key, default: []].append(reminder)
            if names[key] == nil { names[key] = person }
        }
        let known = people.map { $0.lowercased() }
        let others = items.keys.filter { !known.contains($0) }.sorted()
        var seen = Set<String>()
        var groups: [ToDoGroup] = []
        for (key, name) in zip(known, people) + others.map({ ($0, names[$0] ?? $0) }) {
            guard let theirs = items[key], seen.insert(key).inserted else { continue }
            groups.append(ToDoGroup(id: "person:" + key, title: name, items: theirs))
        }
        if !untagged.isEmpty { groups.append(ToDoGroup(id: "everyone", title: everyone, items: untagged)) }
        return groups
    }

    /// Two lists can share a name, in different accounts, so each list is a section of its own.
    /// A list tagged with a family member says so, as the reminder form does: "Chores (Sam)".
    private static func byList(_ open: [FamilyReminder]) -> [ToDoGroup] {
        var items: [String: [FamilyReminder]] = [:]
        for reminder in open { items[reminder.listID, default: []].append(reminder) }
        let groups = items.compactMap { id, items -> (name: String, group: ToDoGroup)? in
            guard let first = items.first else { return nil }
            let name = first.listTitle.isEmpty ? untitledList : first.listTitle
            let title = first.person.map { "\(name) (\($0))" } ?? name
            return (name, ToDoGroup(id: "list:" + id, title: title, items: items))
        }
        return groups.sorted { ($0.name.lowercased(), $0.group.id) < ($1.name.lowercased(), $1.group.id) }.map(\.group)
    }
}
