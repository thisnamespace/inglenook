import Foundation

/// Family names swapped for labels such as "Child B" in what goes to a brain off the device, and
/// put back on the device in what comes back.
///
/// A cloud brain sees each person as a label unless Profiles is shown to it at Everything, which
/// only a brain on the user's own key can be (rule 8, asked of
/// `AccessPolicy.cloudVisibility(for:yourKey:)`). The labels are the profiles' own (`ProfileLabels`),
/// so "Child B" means the same person in a profile, an event title and the question. A name given
/// to a calendar or list in Settings, People that has no profile gets "Person" and the next letter.
///
/// A name is swapped wherever it stands as a word and starts with a capital, as names are written:
/// "May's swimming" becomes "Adult A's swimming", and "you may" is left alone.
public struct NameMask: Sendable, Equatable {
    /// Each name with its label, longest name first.
    public let pairs: [(name: String, label: String)]

    public static func == (lhs: NameMask, rhs: NameMask) -> Bool {
        lhs.pairs.map(\.name) == rhs.pairs.map(\.name) && lhs.pairs.map(\.label) == rhs.pairs.map(\.label)
    }

    /// - Parameter people: every other name the family uses, such as `Vault.people`.
    public init(profiles: ProfileBook, people: [String] = []) {
        let labels = profiles.labels
        var pairs: [(name: String, label: String)] = []
        var taken = Set<String>()
        for profile in profiles.people where !ProfileBook.isUntouchedPlaceholder(profile) {
            let name = ProfileText.oneLine(profile.name)
            guard name.count >= Self.shortestName, let label = labels.label(for: profile.id),
                  taken.insert(ProfileText.folded(name)).inserted else { continue }
            pairs.append((name, label))
        }
        var next = profiles.people.count
        for raw in people {
            let name = ProfileText.oneLine(raw)
            guard name.count >= Self.shortestName, taken.insert(ProfileText.folded(name)).inserted else { continue }
            pairs.append((name, "Person \(ProfileLabels.letters(next))"))
            next += 1
        }
        self.pairs = pairs.sorted { $0.name.count > $1.name.count }
    }

    /// The mask a kept thread wrote down: each label with the name it stood for.
    public init(labels: [String: String]) {
        pairs = labels.map { (name: $0.value, label: $0.key) }.sorted { $0.name.count > $1.name.count }
    }

    /// Each label with the name it stands for.
    public var labels: [String: String] {
        Dictionary(pairs.map { ($0.label, $0.name) }, uniquingKeysWith: { first, _ in first })
    }

    /// A one-letter name would be swapped out of every sentence.
    static let shortestName = 2

    /// The mask for a send to this brain, or nil when names may go: a brain on this device, or
    /// Profiles shown at Everything to a brain on the user's own key.
    public static func forBrain(_ kind: BrainKind, policy: AccessPolicy, profiles: ProfileBook,
                                people: [String]) -> NameMask? {
        guard namesAreSwapped(for: kind, policy: policy) else { return nil }
        return NameMask(profiles: profiles, people: people)
    }

    /// True when this brain is sent labels in place of names.
    public static func namesAreSwapped(for kind: BrainKind, policy: AccessPolicy) -> Bool {
        kind.leavesDevice && policy.cloudVisibility(for: .profiles, yourKey: kind.usesYourKey) < .full
    }

    public var isEmpty: Bool { pairs.isEmpty }

    // MARK: Going out

    /// Each name in the text as its label.
    public func masking(_ text: String) -> String {
        replace(in: text, from: pairs.map(\.name), to: pairs.map(\.label), capitalOnly: true)
    }

    public func masking(_ turns: [ConversationTurn]) -> [ConversationTurn] {
        turns.map { ConversationTurn(role: $0.role, text: masking($0.text)) }
    }

    // MARK: Coming back

    /// Each label in the brain's words as the name, whatever its case.
    public func unmasking(_ text: String) -> String {
        let byLabel = pairs.sorted { $0.label.count > $1.label.count }
        return replace(in: text, from: byLabel.map(\.label), to: byLabel.map(\.name), capitalOnly: false)
    }

    /// An action with each label in its arguments as the name, so "Child B's swimming" is added as
    /// "Sam's swimming". The tool and everything else stay as they are.
    public func unmasking(_ action: ProposedAction) -> ProposedAction {
        var copy = action
        copy.arguments = action.arguments.mapValues(unmasking)
        return copy
    }

    /// The same, with each name in its arguments as the label.
    public func masking(_ action: ProposedAction) -> ProposedAction {
        var copy = action
        copy.arguments = action.arguments.mapValues(masking)
        return copy
    }

    // MARK: Swapping

    /// One pass over the text, so a label put in is never read again as a name.
    private func replace(in text: String, from: [String], to: [String], capitalOnly: Bool) -> String {
        guard !from.isEmpty, !text.isEmpty else { return text }
        let alternatives = from.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        let pattern = "(?<![\\p{L}\\p{N}_])(?:" + alternatives + ")(?![\\p{L}\\p{N}_])"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return text }
        let folded = from.map(ProfileText.folded)
        let source = text as NSString
        var result = ""
        var last = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            let found = source.substring(with: match.range)
            guard let index = folded.firstIndex(of: ProfileText.folded(found)),
                  !capitalOnly || found.first?.isUppercase == true else { continue }
            result += source.substring(with: NSRange(location: last, length: match.range.location - last)) + to[index]
            last = match.range.location + match.range.length
        }
        return result + source.substring(from: last)
    }
}

extension BrainReply {
    /// The reply with each label as the name it stands for: the words, the actions' arguments, a
    /// proposed skill's name and instruction, and facts to remember. Ids are left as they are.
    public func unmasking(_ mask: NameMask?) -> BrainReply {
        guard let mask, !mask.isEmpty else { return self }
        var copy = self
        copy.reply = mask.unmasking(reply)
        copy.actions = actions.map(mask.unmasking)
        copy.skills = skills.map { draft in
            var draft = draft
            draft.name = mask.unmasking(draft.name)
            draft.instruction = mask.unmasking(draft.instruction)
            return draft
        }
        copy.memories = memories.map(mask.unmasking)
        return copy
    }
}
