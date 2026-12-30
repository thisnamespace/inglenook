import Foundation

// What follows the day in a spoken morning (30 Dec 2026): the BBC's headlines, if News headlines is on, and "Then play".
// Then play is a link: it opens a podcast in Apple's Podcasts app on the person's own tap or words. Inglenook contacts
// nobody for it and plays nothing itself.

/// A podcast in Apple Podcasts: its number there, and a name to show and say.
public struct Podcast: Codable, Sendable, Hashable, Identifiable {
    /// Apple's number for it.
    public let id: String
    public let name: String

    /// - Parameter id: digits only, so the address can be nobody else's. Nil otherwise.
    public init?(id: String, name: String) {
        guard (5...12).contains(id.count), id.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        let name = String(SavedEmail.oneLine(name).prefix(60))
        self.id = id
        self.name = name.isEmpty ? "Podcast" : name
    }

    enum CodingKeys: String, CodingKey { case id, name }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let read = Podcast(id: try c.decode(String.self, forKey: .id), name: (try? c.decode(String.self, forKey: .name)) ?? "") else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "Not a podcast's number")
        }
        self = read
    }

    /// Its page in Apple Podcasts. It says which podcast, and nothing else.
    public var link: URL? { URL(string: "https://podcasts.apple.com/podcast/id\(id)") }

    /// The two offered first.
    public static let offered = [Podcast(id: "1440133626", name: "Today in Focus"), Podcast(id: "1200361736", name: "The Daily")].compactMap { $0 }

    public enum Problem: Error, Equatable, Sendable {
        case noLink, alreadyThere, full

        public var message: String {
            switch self {
            case .noLink: "Paste a link from Apple Podcasts. In Podcasts, open the show, tap the three dots, then Share Show and Copy."
            case .alreadyThere: "That one is on the list already."
            case .full: "The list is full. Delete one first."
            }
        }
    }

    /// From a link shared out of Apple Podcasts, with a name before it if the person typed one. A link to one episode is
    /// taken as its show. No other address will do.
    public static func read(_ text: String) throws -> Podcast {
        guard let link = CaptureReader.links(in: text).first, let url = URL(string: link), url.scheme?.lowercased() == "https",
              url.host?.lowercased() == "podcasts.apple.com", url.user == nil, url.port == nil else { throw Problem.noLink }
        let parts = url.path.split(separator: "/").map(String.init)
        guard let place = parts.lastIndex(where: { $0.hasPrefix("id") }) else { throw Problem.noLink }
        let edges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;:-"))
        var name = text.replacingOccurrences(of: link, with: " ").trimmingCharacters(in: edges)
        // "today-in-focus", from the link.
        if name.isEmpty, place > 0, parts[place - 1] != "podcast" {
            let words = parts[place - 1].replacingOccurrences(of: "-", with: " ")
            name = words.prefix(1).uppercased() + words.dropFirst()
        }
        guard let podcast = Podcast(id: String(parts[place].dropFirst(2)), name: name) else { throw Problem.noLink }
        return podcast
    }
}

/// The person's choices for it, in the vault and listed in What Inglenook knows. Never a headline.
public struct MorningExtras: Codable, Sendable, Hashable {
    public static let counts = [3, 5, 8]
    public static let maxPodcasts = 6
    public static let none = MorningExtras()

    /// How many headlines are read out.
    public private(set) var count = 3
    /// The headlines follow the day in "Good morning". Nothing is fetched unless News headlines is on.
    public var inMorning = true
    /// Leave out upsetting ones while children are up. On to start with: a phone read aloud is heard by the room.
    public var gentle = true
    /// The ones to offer after the morning. The first is the one "Play" plays.
    public private(set) var podcasts: [Podcast] = []

    public init() {}

    enum CodingKeys: String, CodingKey { case count, inMorning, gentle, podcasts }

    /// Every part may be missing, or be one this version can't read, without losing the rest.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        setCount((try? c.decodeIfPresent(Int.self, forKey: .count)) ?? 3)
        inMorning = (try? c.decodeIfPresent(Bool.self, forKey: .inMorning)) ?? true
        gentle = (try? c.decodeIfPresent(Bool.self, forKey: .gentle)) ?? true
        for podcast in ((try? c.decodeIfPresent([Lenient<Podcast>].self, forKey: .podcasts)) ?? []).compactMap(\.value) { try? add(podcast) }
    }

    public mutating func setCount(_ new: Int) { count = Self.counts.contains(new) ? new : 3 }

    public mutating func add(_ podcast: Podcast) throws {
        guard !podcasts.contains(where: { $0.id == podcast.id }) else { throw Podcast.Problem.alreadyThere }
        guard podcasts.count < Self.maxPodcasts else { throw Podcast.Problem.full }
        podcasts.append(podcast)
    }

    public mutating func remove(_ id: Podcast.ID) { podcasts.removeAll { $0.id == id } }

    /// Puts one first, to be the one offered.
    public mutating func putFirst(_ id: Podcast.ID) {
        guard let index = podcasts.firstIndex(where: { $0.id == id }) else { return }
        podcasts.insert(podcasts.remove(at: index), at: 0)
    }

    /// When children are taken to be up.
    public static let childrenAreUp = 5..<21

    public func isGentle(at now: Date, calendar: Calendar) -> Bool {
        gentle && Self.childrenAreUp.contains(calendar.component(.hour, from: now))
    }

    // MARK: Then play

    /// The last thing a spoken morning says, once something is chosen. An answer is the person's own words, never a yes.
    public var playWords: String? { podcasts.first.map { "Say play for \($0.name)." } }

    private static let first: Set<String> = [
        "then play", "play my podcast", "play the podcast", "play a podcast", "open my podcast", "open the podcast", "start my podcast", "start the podcast"
    ]

    /// Which podcast someone asked for, of the ones on their list: by its name, or the first of them.
    /// - Parameter afterMorning: it is the next thing said after the morning, so "play" alone is enough.
    public func podcast(askedFor text: String, afterMorning: Bool, name: String? = nil) -> Podcast? {
        guard let top = podcasts.first else { return nil }
        let words = NewsAsk.words(text, name: name), line = words.joined(separator: " ")
        if Self.first.contains(line) || (afterMorning && ["play", "play it"].contains(line)) { return top }
        for opening in [["then", "play"], ["play"], ["open"], ["start"]] where words.starts(with: opening) {
            var asked = Array(words.dropFirst(opening.count))
            if asked.count > 1, asked.last == "podcast" { asked.removeLast() }
            guard !asked.isEmpty else { return nil }
            return podcasts.first { Self.bare(NewsAsk.words($0.name)) == Self.bare(asked) }
        }
        return nil
    }

    /// "Daily" is The Daily.
    private static func bare(_ words: [String]) -> [String] { words.count > 1 && words.first == "the" ? Array(words.dropFirst()) : words }

    // MARK: The guide's words

    /// A morning with no hands: Apple's own actions, one after another, in a shortcut the person makes.
    public static let handsFreeSteps = [
        "Tap Open Shortcuts below. If it asks you to describe a shortcut, tap Edit.",
        "Tap Automation, then Alarm, and choose Is Stopped and your alarm.",
        "Tap the arrow beside Alarm. Automation is on, and Confirm Before Run is off.",
        "Search the actions for Good morning, and add the one from Inglenook.",
        "Add the action Wait, and set how long the day takes to say: 1 minute, or 2 with headlines.",
        "Add the action Play Podcast, and choose your podcast.",
        "Go back, and it's saved."
    ]
}
