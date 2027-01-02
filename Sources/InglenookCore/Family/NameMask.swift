import Foundation

/// Family names swapped for labels such as "Child B" in what goes to a brain off the device, and
/// put back on the device in what comes back.
///
/// A cloud brain sees each person as a label unless Profiles is shown to it at Everything, which
/// only a brain on the user's own key can be (rule 8, asked of
/// `AccessPolicy.cloudVisibility(for:yourKey:)`). The labels are the profiles' own (`ProfileLabels`),
/// so "Child B" means the same person in a profile, an event title and the question. A name given
/// to a calendar or list in Settings, People and invites that has no profile gets "Person" and the next letter.
///
/// A name is swapped wherever it stands as a word, with or without its capital or its accents, and so are the
/// other names someone goes by and the first part of a full name. One that is also an ordinary word needs its capital:
/// "May's swimming" becomes "Adult A's swimming", and "you may" is left alone.
public struct NameMask: Sendable, Equatable {
    /// Each name with its label, longest name first.
    public let pairs: [(name: String, label: String)]
    /// Other ways a person is named, such as "Izzy" or the "Isla" of "Isla Okafor". Only for going out: what
    /// comes back is put back as the name in `pairs`.
    private var aliases: [(name: String, label: String)] = []

    public static func == (lhs: NameMask, rhs: NameMask) -> Bool {
        lhs.pairs.map(\.name) == rhs.pairs.map(\.name) && lhs.pairs.map(\.label) == rhs.pairs.map(\.label)
    }

    /// - Parameters:
    ///   - people: every other name the family uses, such as `Vault.people`.
    ///   - visitors: people who visit (`VisitorBook`). Lettered after the family, so their labels don't move
    ///     the family's.
    public init(profiles: ProfileBook, people: [String] = [], visitors: [String] = []) {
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
        for raw in people + visitors {
            let name = ProfileText.oneLine(raw)
            guard name.count >= Self.shortestName, taken.insert(ProfileText.folded(name)).inserted else { continue }
            pairs.append((name, "Person \(ProfileLabels.letters(next))"))
            next += 1
        }
        self.pairs = pairs.sorted { $0.name.count > $1.name.count }
        for profile in profiles.people where !ProfileBook.isUntouchedPlaceholder(profile) {
            guard let label = labels.label(for: profile.id) else { continue }
            let first = ProfileText.oneLine(profile.name).split(separator: " ")
            let others = profile.alsoCalled + (first.count > 1 ? [String(first[0])] : [])
            for raw in others {
                let name = ProfileText.oneLine(raw)
                guard name.count > Self.shortestName, taken.insert(ProfileText.folded(name)).inserted else { continue }
                aliases.append((name, label))
            }
        }
        // "Ottilie" for "Auntie Ottilie". One that two visitors share goes as the first's label: it must
        // never leave as it is.
        for raw in visitors {
            let name = ProfileText.oneLine(raw)
            guard let label = pairs.first(where: { $0.name == name })?.label, let short = Visitor.shortName(of: name),
                  taken.insert(ProfileText.folded(short)).inserted else { continue }
            aliases.append((short, label))
        }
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
                                people: [String], visitors: [String] = []) -> NameMask? {
        guard namesAreSwapped(for: kind, policy: policy) else { return nil }
        return NameMask(profiles: profiles, people: people, visitors: visitors)
    }

    /// True when this brain is sent labels in place of names.
    public static func namesAreSwapped(for kind: BrainKind, policy: AccessPolicy) -> Bool {
        kind.leavesDevice && policy.cloudVisibility(for: .profiles, yourKey: kind.usesYourKey) < .full
    }

    public var isEmpty: Bool { pairs.isEmpty }

    // MARK: Going out

    /// Each name in the text as its label.
    public func masking(_ text: String) -> String {
        let all = (pairs + aliases).sorted { $0.name.count > $1.name.count }
        return replace(in: text, from: all.map(\.name), to: all.map(\.label), capitalOnly: true)
    }

    public func masking(_ turns: [ConversationTurn]) -> [ConversationTurn] {
        turns.map { ConversationTurn(role: $0.role, text: masking($0.text), typed: $0.typed) }
    }

    /// Each name that is swapped in some text, as it is written there, with its label.
    public func written(in text: String) -> [(name: String, label: String)] {
        var found: [(name: String, label: String)] = [], left = text
        for one in (pairs + aliases).sorted(by: { $0.name.count > $1.name.count }) {
            guard let range = left.range(of: one.name, options: [.caseInsensitive, .diacriticInsensitive]) else { continue }
            let without = replace(in: left, from: [one.name], to: [" "], capitalOnly: true)
            guard without != left else { continue }
            found.append((String(left[range]), one.label))
            left = without
        }
        return found
    }

    /// The labels this puts in some words, because the names they stand for are there.
    public func labels(putIn texts: [String]) -> Set<String> {
        Set((pairs + aliases).filter { one in
            texts.contains { replace(in: $0, from: [one.name], to: [""], capitalOnly: true) != $0 }
        }.map(\.label))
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

    /// Names that are also ordinary words, so without a capital they are left alone. A name of two letters
    /// is treated as one too.
    static func isAlsoAWord(_ folded: String) -> Bool { folded.count < 3 || words.contains(folded) }

    private static let words: Set<String> = [
        "adult", "amber", "angel", "april", "art", "ash", "august", "autumn", "bay", "bea", "belle", "bill", "blake", "bob", "brook",
        "bud", "carol", "chase", "chip", "christian", "clay", "cliff", "colt", "coral", "crystal", "daisy", "dale", "dawn", "dean", "dee",
        "dick", "dot", "drew", "duke", "earl", "eve", "faith", "fay", "fern", "flora", "forest", "frank", "gale", "gene", "ginger",
        "glen", "grace", "gran", "grandad", "grandma", "grant", "gray", "guy", "hal", "harmony", "harper", "harry", "hazel", "heath",
        "heather", "holly", "honey", "hope", "hunter", "iris", "ivy", "jack", "jade", "jasmine", "jay", "jewel", "john", "joy",
        "june", "king", "lance", "lane", "lark", "laurel", "lee", "leo", "lily", "major", "mark", "marina", "mason", "max", "may", "mercy", "mike",
        "miles", "mum", "dad", "mummy", "daddy", "nan", "nana", "nick", "olive", "opal", "page", "pansy", "pat", "patience", "peg",
        "penny", "pearl", "pepper", "percy", "poppy", "prince", "ray", "red", "reed", "rich", "river", "rob", "robin", "rock",
        "rose", "rosemary", "ruby", "rusty", "sage", "sandy", "sky", "skip", "stone", "storm", "sue", "summer", "sunny", "tab",
        "teddy", "tony", "trinity", "troy", "van", "vera", "victor", "violet", "ward", "warren", "wade", "will", "willow", "winter", "woody", "wren"
    ]

    /// One pass over the text, so a label put in is never read again as a name.
    private func replace(in text: String, from: [String], to: [String], capitalOnly: Bool) -> String {
        guard !from.isEmpty, !text.isEmpty else { return text }
        // "Zoe" is typed for Zoë, so names are looked for with their accents taken off on both sides.
        let plain = Unaccented(text)
        let alternatives = from.map { NSRegularExpression.escapedPattern(for: Unaccented($0).text) }.joined(separator: "|")
        let pattern = "(?<![\\p{L}\\p{N}_])(?:" + alternatives + ")(?![\\p{L}\\p{N}_])"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return capitalOnly ? "" : text }
        let folded = from.map(ProfileText.folded)
        var result = ""
        var last = text.startIndex
        for match in regex.matches(in: plain.text, range: NSRange(location: 0, length: plain.text.utf16.count)) {
            let range = plain.original(match.range)
            let found = String(text[range])
            guard let index = folded.firstIndex(of: ProfileText.folded(found)),
                  !capitalOnly || found.first?.isUppercase == true || !Self.isAlsoAWord(folded[index]) else { continue }
            result += text[last..<range.lowerBound] + to[index]
            last = range.upperBound
        }
        return result + text[last...]
    }

    /// Some text with the accents off its letters, and where each part of it stands in the text it came from.
    private struct Unaccented {
        let text: String
        private let whole: String
        /// The place in `whole` of each UTF-16 unit of `text`. Nil when nothing was changed, as with most text.
        private let places: [String.Index]?

        init(_ whole: String) {
            self.whole = whole
            guard !whole.utf8.allSatisfy({ $0 < 0x80 }) else {
                text = whole
                places = nil
                return
            }
            var plain = "", places: [String.Index] = []
            for index in whole.indices {
                let letter = whole[index]
                let bare = letter.isASCII || !letter.isLetter ? String(letter)
                    : String(letter).folding(options: .diacriticInsensitive, locale: nil)
                plain += bare
                places += Array(repeating: index, count: bare.utf16.count)
            }
            text = plain
            self.places = places
        }

        /// The whole letters a match covers.
        func original(_ range: NSRange) -> Range<String.Index> {
            guard let places else {
                let start = whole.utf16.index(whole.startIndex, offsetBy: range.location)
                return start..<whole.utf16.index(start, offsetBy: range.length)
            }
            let end = range.location + range.length
            return places[range.location]..<(end < places.count ? places[end] : whole.endIndex)
        }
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
