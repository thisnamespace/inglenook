import Foundation

/// The page a line sends someone to. Inglenook says "Add one in Settings, AI" in many places, and each has the page one tap
/// away: nobody has to go and look for it (agreed 2 Jan 2027, never a dead end).
public enum WayThere: Hashable, Sendable, Identifiable {
    case source(ConnectorID)
    case place(SettingsPlace)

    public var id: Self { self }

    /// The words on the button.
    public var title: String {
        switch self {
        case .source(let id): "Open \(ConnectorManifest.manifest(for: id).name)"
        case .place(.brain): "Open AI settings"
        case .place(let place): "Open \(place.title)"
        }
    }

    /// What someone is told to do there. A line that only says where something is listed has no button.
    private static let asks = #"(?i)\b(?:add|added|allow|check it|choose|change that|set|switch|switched on|turn|type it|top it up)\b"#

    /// Where these words send someone, or nil where they don't.
    public static func named(in words: String) -> WayThere? {
        guard words.range(of: asks, options: .regularExpression) != nil else { return nil }
        guard let start = words.range(of: "Settings, ") else { return words.contains("AI in Settings.") ? .place(.brain) : nil }
        // "Settings, AI, AI costs, and they are held by cost": the furthest page that is a name.
        let sentence = words[start.upperBound...].prefix { !".!?:;\n".contains($0) }
        let steps = sentence.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let first = steps.first else { return nil }
        if first.hasPrefix("Connections") {
            if steps.count > 1, let id = source(named: steps[1]) { return .source(id) }
            // "Turn on Reminders in Settings, Connections to see chores here."
            let before = words[..<start.lowerBound].split(whereSeparator: { ".!?\n".contains($0) }).last.map(String.init) ?? ""
            return source(in: before).map(WayThere.source) ?? .place(.connections)
        }
        for step in steps.prefix(3).reversed() { if let place = place(named: step) { return .place(place) } }
        return nil
    }

    private static func starts(_ words: String, with name: String) -> Bool {
        words.hasPrefix(name) && !(words.dropFirst(name.count).first?.isLetter ?? false)
    }

    private static func place(named words: String) -> SettingsPlace? {
        SettingsPlace.allCases.filter { !$0.isASheet && starts(words, with: $0.title) }.max { $0.title.count < $1.title.count }
    }

    private static func source(named words: String) -> ConnectorID? {
        ConnectorID.allCases.filter { starts(words, with: ConnectorManifest.manifest(for: $0).name) }
            .max { ConnectorManifest.manifest(for: $0).name.count < ConnectorManifest.manifest(for: $1).name.count }
    }

    /// The one source a sentence names, or nil for none or for more than one.
    private static func source(in sentence: String) -> ConnectorID? {
        let found = ConnectorID.allCases.filter { id in
            let name = NSRegularExpression.escapedPattern(for: ConnectorManifest.manifest(for: id).name)
            return sentence.range(of: "\\b\(name)\\b", options: .regularExpression) != nil
        }
        return found.count == 1 ? found[0] : nil
    }
}
