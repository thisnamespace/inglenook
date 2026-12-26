import Foundation

/// A source switched on in Inglenook that iOS or macOS no longer lets it read: the permission was
/// taken away in the Settings app. Not read is not free. A brain given no events would say the week
/// is empty, so every brain is told, in the context, that the source couldn't be read, and the
/// Mac connector says so instead of "No events in that period".
///
/// The note holds no family data, only that a source couldn't be read, so it reaches every brain
/// that may read the source at all, at any cloud visibility (rule 8 cuts what a source holds, and
/// this holds nothing of it).
public enum UnreadableSource {
    /// Marks the note's id. EventKit identifiers, reminder ids and fact ids never start with it.
    static let idPrefix = "unreadable:"

    /// The line for the context, first among the items so a small model's window keeps it.
    public static func contextItem(_ source: ConnectorID) -> ContextItem {
        ContextItem(id: idPrefix + source.rawValue, source: source, title: brainLine(source))
    }

    /// Whether an item is this note, and not an event or a reminder.
    public static func isNote(_ item: ContextItem) -> Bool { item.id.hasPrefix(idPrefix) }

    /// What a brain is told. In the title, since a summary visibility drops the detail.
    static func brainLine(_ source: ConnectorID) -> String {
        switch source {
        case .reminders:
            return "Reminders can't be read: access is off in the device's Settings app. Nothing is known about "
                + "what is due, so never say that nothing is due or that the list is clear; say the reminders couldn't be read."
        default:
            return "Calendars can't be read: access is off in the device's Settings app. Nothing is known about "
                + "any day, so never say a day or a week is free; say the calendars couldn't be read."
        }
    }

    /// What the Mac connector answers an AI app in place of an empty list.
    public static func connectorLine(_ source: ConnectorID) -> String {
        let things = source == .reminders ? "reminders" : "calendars"
        return "Inglenook can't read the family's \(things): access is off in the Settings app on this Mac. "
            + "This says nothing about whether anything is on or due."
    }
}

extension AskSourcesOff {
    /// The sources a question is about that are on in Inglenook but that the system won't let it
    /// read, so the answer couldn't see them. Ask says so under the answer, never that it is free.
    public static func refusedBySystem(_ question: String, policy: AccessPolicy,
                                       refused: Set<ConnectorID>) -> [ConnectorID] {
        about(question).filter { policy.allows(.read, on: $0) && refused.contains($0) }
    }
}
