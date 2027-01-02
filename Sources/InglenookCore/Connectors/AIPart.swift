import Foundation

/// The sources that ask an AI company on the person's own key, and what each tells it. A group may switch these on with the
/// rest, after one page that names the company and says what every one ticked sends (agreed 2 Jan 2027). Each still has its
/// own page and its own switch, and what each asks before a send stays as it is: the words or the picture on the screen,
/// and a tap.
public enum AIPart {
    public static let all: [ConnectorID] = [.webSearch, .askPictures, .storyBooks, .storyPictures, .newStickers, .foodPhotos, .workoutPlans,
                                            .fridgePhotos, .placeSorting, .placeLogos]

    /// The AI it asks: the one chosen for questions, or the one company it was built for. Nil where that one can't do it.
    public static func brain(for id: ConnectorID, questions: BrainKind) -> BrainKind? {
        switch id {
        case .askPictures, .newStickers, .foodPhotos, .fridgePhotos, .placeSorting, .placeLogos: .claude
        case .storyPictures: StoryPainting.company.kind
        case .webSearch: WebSearch.supports(questions) ? questions : nil
        case .storyBooks, .workoutPlans: questions.usesYourKey ? questions : nil
        default: nil
        }
    }

    /// What goes, and when. In step with each source's own page and its row in the README.
    public static func sends(_ id: ConnectorID) -> String {
        switch id {
        case .webSearch: "Each search, with names, addresses and contact details taken out first. Someone in the family may go as their age. You don't see a search before it goes, but the Sent log keeps its words for 30 days."
        case .askPictures: "A photo, PDF or text file you add to a question, when you tap Send or say yes."
        case .storyBooks: "What your story friends are like and what you type for the story. You see the words first. Never a child's name, age or photo."
        case .storyPictures: "What a friend looks like, the words of the page, the age group and the pictures you've agreed. A child's drawing only if you say so each time. You see it all first."
        case .newStickers: "The few words you type, such as \u{201C}a purple dragon\u{201D}. You see them first."
        case .foodPhotos: "A photo of your own meal, only if you ask for another opinion, look at it and tap Send."
        case .workoutPlans: "Your kit, goal and days, what to leave out and your answers. What you did lately only if you tick it. You see the words first. Never your weight or age, or anything from Apple Health."
        case .fridgePhotos: "A photo of your fridge or cupboard, when you look at it and tap Send."
        case .placeSorting: "Names of places from a statement, after you've looked at the list. Never an amount or a day."
        case .placeLogos: "Names of places with no logo, after you've looked at the list. Never an amount or a day."
        default: ConnectorManifest.manifest(for: id).reads
        }
    }

    /// One company, and what was ticked that asks it.
    public struct Told: Sendable, Equatable, Identifiable {
        public let brain: BrainKind
        public let sources: [ConnectorID]
        public var id: String { brain.rawValue }
        /// "Claude, from Anthropic".
        public var title: String { "\(WebSearch.searcher(brain) ?? brain.name), from \(company)" }
        public var company: String { WebSearch.provider(brain) ?? brain.name }
    }

    /// What was ticked, by the company each tells. Empty where nothing ticked asks one, so there is no page to read.
    public static func told(_ ticked: Set<ConnectorID>, questions: BrainKind) -> [Told] {
        let asked = all.filter { ticked.contains($0) }.compactMap { id in brain(for: id, questions: questions).map { (id, $0) } }
        return BrainKind.allCases.compactMap { kind in
            let own = asked.filter { $0.1 == kind }.map(\.0)
            return own.isEmpty ? nil : Told(brain: kind, sources: own)
        }
    }

    /// The switch its own page would save.
    public static func grant(for id: ConnectorID) -> Grant {
        [.storyBooks, .workoutPlans].contains(id) ? Grant(access: .read, cloudVisibility: .full) : Grant(access: .read)
    }
}

extension Vault {
    /// Whether an AI part is off and has all it needs: its company's key, someone it may be for, and what it is part of.
    public func mayOffer(aiPart id: ConnectorID) -> Bool {
        guard AIPart.all.contains(id), !isOn(id), let kind = AIPart.brain(for: id, questions: brain(for: .ask).kind) else { return false }
        switch id {
        case .storyPictures: return ownBrainKey(for: kind) != nil
        case .foodPhotos: return brainKey(for: kind) != nil && FoodPhotos.person(in: profiles) != nil
        case .fridgePhotos: return brainKey(for: kind) != nil && fridgePhotosProblem == nil && meals.pantry.isOn
        default: return brainKey(for: kind) != nil
        }
    }

    /// The company whose key an AI part still waits for. Nil when it has one, or the AI chosen for questions can't do it.
    public func aiKeyMissing(for id: ConnectorID) -> BrainKind? {
        guard AIPart.all.contains(id), !isOn(id), let kind = AIPart.brain(for: id, questions: brain(for: .ask).kind) else { return nil }
        return (id == .storyPictures ? ownBrainKey(for: kind) : brainKey(for: kind)) == nil ? kind : nil
    }
}
