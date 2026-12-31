import Foundation

/// One setting's change in a few plain words. A key is only ever said to be there or not.
enum SetupWords {
    static func line(_ name: String, from: JSONValue, to: JSONValue) -> String {
        let parts = name.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        switch parts.first ?? "" {
        case "source":
            guard parts.count >= 3, let id = ConnectorID(rawValue: parts[1]) else { return "A source" }
            let source = ConnectorManifest.manifest(for: id).name
            switch parts[2] {
            case "access": return "\(source) is now \(AccessLevel(rawValue: word(to))?.label ?? "changed")"
            case "cloud": return "\(source), what a cloud AI sees: \(CloudVisibility(rawValue: word(to))?.label ?? "changed")"
            case "act": return "\(source): whether a cloud AI may act"
            default: return "\(source): what may be done without asking"
            }
        case "learning":
            let source = parts.count > 1 ? LearningSource(rawValue: parts[1]) : nil
            return "Learning from \(source?.name.lowercased() ?? "a source")"
        case "shortcuts": return "Which Shortcuts may run"
        case "brain": return "Which AI answers"
        case "feature": return "\(parts.count > 1 ? BrainFeature(rawValue: parts[1])?.name ?? "A feature" : "A feature"): which AI answers"
        case "models": return "Which models can be chosen"
        case "size": return "Choosing the model"
        case "web": return "Web search"
        case "uses": return "What you use"
        case "home": return "Home's layout"
        case "keep": return "How long conversations are kept"
        case "mornings": return "How the morning ends"
        case "mailSenders": return "Which senders to look out for"
        case "shareKeys": return to == .bool(false) ? "AI keys are no longer shared" : "AI keys are shared"
        case "key":
            let kind = parts.count > 1 ? BrainKind(rawValue: parts[1])?.name ?? "AI" : "AI"
            if to == .null { return "Your \(kind) key is deleted" }
            return from == .null ? "Your \(kind) key is added" : "Your \(kind) key is replaced"
        default: return "A setting"
        }
    }

    private static func word(_ value: JSONValue) -> String {
        if case .string(let text) = value { text } else { "" }
    }
}
