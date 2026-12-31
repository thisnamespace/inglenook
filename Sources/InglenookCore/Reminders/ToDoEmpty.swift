import Foundation

/// What To do says when it has no rows to show.
public enum ToDoEmpty: Sendable, Equatable {
    /// There is nothing on the list at all.
    case nothingToDo
    /// There is, and none of it matches what was typed in Search.
    case noMatches(String)

    /// Nil where there are rows, and where none show for any reason but a search.
    /// - Parameters:
    ///   - hasAny: whether the list has anything on it before the search.
    ///   - showsAny: whether any of it is on screen.
    public static func of(hasAny: Bool, showsAny: Bool, search: String) -> ToDoEmpty? {
        guard hasAny else { return .nothingToDo }
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return showsAny || query.isEmpty ? nil : .noMatches(query)
    }
}
