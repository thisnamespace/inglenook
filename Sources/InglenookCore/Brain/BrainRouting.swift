import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// A brain for each feature (docs/plans/brain-per-feature.md, and Michael's decisions of 22 Dec
// 2026). Every feature that asks a brain may use its own, picked from the brains already set up.
// The default for each is Standard, the one brain chosen in Settings, AI, so an older vault
// behaves as before. What a brain sees and may do still follows the brain the feature actually
// used: `ContextGate`, `ActionValidator`, the consent sheet and the Sent log are all asked with it.

/// A feature that asks a brain.
public enum BrainFeature: String, Codable, Sendable, CaseIterable, Identifiable {
    /// Ask, by typing or speaking, Talk to Inglenook, and Siri's Add a family event.
    case ask
    /// Break this down on a to-do, and Sort what's on my mind in Ask.
    case breakDown
    /// Ask for a suggestion, on a check-in's History.
    case checkInSuggestions
    /// Ask for meal ideas, from the week of meals.
    case mealIdeas
    /// Skills that run on their own.
    case skills
    /// "I'm stuck" in Sit with me.
    case sitWithMe
    /// Ask a brain about a capture.
    case capture
    /// Checking prices for Cheapest of rules.
    case priceChecks
    /// Finding dates in Gmail. Only Apple's model on this device is shown mail; with any other
    /// brain the rules read it alone, because Gmail's cloud ceiling is Nothing.
    case mail

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .ask: "Questions"
        case .breakDown: "Break this down"
        case .checkInSuggestions: "Check-in suggestions"
        case .mealIdeas: "Meal ideas"
        case .skills: "Running skills"
        case .sitWithMe: "Sit with me"
        case .capture: "Capture"
        case .priceChecks: "Price checks"
        case .mail: "Mail"
        }
    }

    /// One line on what the feature covers, under its choice in Settings, AI.
    public var summary: String {
        switch self {
        case .ask: "Questions you type or say, Talk to Inglenook, and events Siri hands over."
        case .breakDown: "Break this down on a to-do, and Sort into tasks in the conversation."
        case .checkInSuggestions: "Ask for a suggestion, on a check-in's History."
        case .mealIdeas: "Ask for meal ideas, on the week of meals."
        case .skills: "Skills you approved, when they run on their own."
        case .sitWithMe: "\u{201C}I'm stuck\u{201D}, and what you say, in Sit with me."
        case .capture: "Asking an AI to find the dates in something you captured."
        case .priceChecks: "Checking prices for your Cheapest of rules."
        case .mail: "Finding dates in Gmail. Only Apple's on-device AI is ever shown mail: with another AI, the rules read it alone."
        }
    }

    /// What the Sent log says a send was for.
    public var purpose: String {
        switch self {
        case .ask: "Question"
        case .breakDown: "Break this down"
        case .checkInSuggestions: "Check-in suggestion"
        case .mealIdeas: "Meal ideas"
        case .skills: "Skill"
        case .sitWithMe: "Sit with me"
        case .capture: "Capture"
        case .priceChecks: "Price check"
        case .mail: "Mail"
        }
    }

    /// The features whose turns go into Ask's conversation. Changing the brain of any of them
    /// starts that conversation afresh, so no earlier turn reaches the new brain.
    public var answersInAsk: Bool {
        switch self {
        case .ask, .breakDown, .checkInSuggestions, .mealIdeas: true
        case .skills, .sitWithMe, .capture, .priceChecks, .mail: false
        }
    }
}

/// The brain chosen for one feature in place of Standard: which brain, and which of its models.
/// The Ollama address is the one set under Standard, so it is kept in one place.
public struct BrainChoice: Codable, Sendable, Hashable {
    public var kind: BrainKind
    public var model: String

    public init(kind: BrainKind, model: String? = nil) {
        self.kind = kind
        let trimmed = model?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.model = trimmed.isEmpty ? kind.defaultModel : trimmed
    }

    /// Full settings for this choice, with the Ollama address from Standard.
    public func settings(ollamaHost: String) -> BrainSettings {
        BrainSettings(kind: kind, model: model, ollamaHost: ollamaHost)
    }
}

public enum BrainRouting {
    /// The brains set up on this vault: Apple's two models, each brain with a saved key, and Ollama
    /// once it has an address. Whether Apple's models run on this device is for the app to say.
    public static func configured(in vault: Vault) -> [BrainKind] {
        BrainKind.allCases.filter { kind in
            switch kind {
            case .onDevice, .privateCloud: true
            case .claude, .openAI, .gemini: vault.brainKey(for: kind) != nil || vault.asksBeforeFamilyKey(kind)
            case .ollama: HostName.host(of: vault.brain.ollamaHost) != nil
            }
        }
    }

    /// The models to offer for one brain, the most useful first. With a key: the company's small, middle
    /// and large ones (`ModelSizes`), then those in use, under Standard and for each feature, then the
    /// brain's starting model, then those the provider listed at the last key check, the newest first.
    /// One the provider said this key can't have is left out, unless it is in use. Apple's models have
    /// one each.
    public static func models(for kind: BrainKind, in vault: Vault) -> [String] {
        guard !kind.runsOnAppleModels else { return [kind.defaultModel] }
        var models: [String] = []
        func add(_ model: String) {
            let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !models.contains(trimmed) { models.append(trimmed) }
        }
        if kind.usesYourKey, configured(in: vault).contains(kind) {
            for size in ModelSize.allCases {
                if let model = ModelSizes.standard(size, kind), vault.mayHave(model, kind) { add(model) }
            }
        }
        if vault.brain.kind == kind { add(vault.brain.model) }
        for feature in BrainFeature.allCases {
            if let choice = vault.brainChoice(for: feature), choice.kind == kind { add(choice.model) }
        }
        if vault.mayHave(kind.defaultModel, kind) { add(kind.defaultModel) }
        let listed = vault.offeredModels(for: kind).filter { !vault.sizing.isMissing($0, kind) }
        (kind.usesYourKey ? newestFirst(listed) : listed).forEach(add)
        return models.isEmpty ? [kind.defaultModel] : models
    }

    /// The model a brain goes by when none was picked: the one under Standard when it is that brain, or
    /// else its starting model.
    public static func usualModel(_ kind: BrainKind, in vault: Vault) -> String {
        vault.brain.kind == kind ? vault.brain.model : kind.defaultModel
    }

    /// What a feature's picker offers, after Standard: one choice for each brain set up, or one for
    /// each model when a brain has more than one.
    public static func choices(in vault: Vault, available: (BrainKind) -> Bool = { _ in true }) -> [BrainChoice] {
        configured(in: vault).filter(available).flatMap { kind in
            models(for: kind, in: vault).map { BrainChoice(kind: kind, model: $0) }
        }
    }

    /// What one feature's picker offers after Standard. The AI that is standard today is the Standard row, so it is on
    /// the list again only where it was chosen for this feature, to stay put when Standard changes. One chosen before
    /// its key was removed stays listed too, so the screen says what is chosen.
    public static func ownChoices(for feature: BrainFeature, in vault: Vault, available: (BrainKind) -> Bool = { _ in true }) -> [BrainChoice] {
        let current = vault.brainChoice(for: feature)
        var offered = choices(in: vault, available: available).filter { $0 == current || !isStandard($0, in: vault) }
        if let current, !offered.contains(current) { offered.append(current) }
        return offered
    }

    private static func isStandard(_ choice: BrainChoice, in vault: Vault) -> Bool {
        choice.kind == vault.brain.kind && (choice.kind == .onDevice || choice.model == vault.brain.model)
    }

    /// The words for one choice: the brain's name, or the model's when the brain offers more than one.
    /// "Claude Opus 5.6" says whose it is, so the company isn't named before it. A model on the user's
    /// own computer can have any name, so it keeps the brain's before it.
    public static func label(_ choice: BrainChoice, in vault: Vault) -> String {
        let offered = models(for: choice.kind, in: vault)
        guard offered.count > 1 else { return choice.kind.name }
        return choice.kind.usesYourKey ? name(choice.model, of: choice.kind, among: offered) : "\(choice.kind.name), \(choice.model)"
    }

    /// `label` for a list to pick from, with what the company's three sizes are each good for:
    /// "Claude Opus 5.6, for hard questions".
    public static func row(_ choice: BrainChoice, in vault: Vault) -> String {
        let words = label(choice, in: vault)
        guard words != choice.kind.name, let size = ModelSizes.size(of: choice.model, choice.kind) else { return words }
        return "\(words), \(SizeWords.goodFor(size))"
    }

    /// The row for no choice of its own, beside those from `ownRow`: "Standard, now Apple's on-device AI".
    public static func standardRow(in vault: Vault) -> String { "Standard, now \(vault.brain.kind.name)" }

    /// `row` for a feature to have as its own. The one that is standard today says how it differs from standing at Standard:
    /// "Always Apple's on-device AI".
    public static func ownRow(_ choice: BrainChoice, in vault: Vault) -> String {
        let words = row(choice, in: vault)
        return isStandard(choice, in: vault) ? "Always \(words)" : words
    }

    /// `label` in a word or two, for the chip in Ask's box, beside a symbol that says whether it
    /// leaves the device: "On device", "Claude Opus 5.5". VoiceOver still reads `label`.
    public static func shortLabel(_ choice: BrainChoice, in vault: Vault) -> String {
        let offered = models(for: choice.kind, in: vault)
        let several = offered.count > 1
        return switch choice.kind {
        case .onDevice: "On device"
        case .privateCloud: "Private Cloud"
        case .claude: several ? name(choice.model, of: .claude, among: offered) : "Claude"
        case .openAI: several ? name(choice.model, of: .openAI, among: offered) : "ChatGPT"
        case .gemini: several ? name(choice.model, of: .gemini, among: offered) : "Gemini"
        case .ollama: several ? choice.model : "Ollama"
        }
    }

    /// A model's identifier as words: "claude-opus-5-5-20270101" is "Claude Opus 5.5". A long number
    /// is a date and is left out.
    static func readable(_ model: String) -> String {
        var words: [String] = []
        var lastWasNumber = false
        for part in ModelPrices.withoutDate(ModelPrices.plainName(model)).split(separator: "-") {
            let isNumber = part.allSatisfy(\.isNumber)
            if isNumber, part.count > 2 { continue }
            if isNumber, lastWasNumber, let last = words.popLast() {
                words.append("\(last).\(part)")
            } else {
                words.append(written[String(part)] ?? (part.prefix(1).uppercased() + part.dropFirst()))
            }
            lastWasNumber = isNumber
        }
        return words.isEmpty ? model : words.joined(separator: " ")
    }

    /// Names their companies write in their own way.
    private static let written = ["gpt": "GPT", "chatgpt": "ChatGPT", "o1": "o1", "o3": "o3", "o4": "o4"]

    /// The other brains set up that could answer instead, after `tried` couldn't, one for each brain.
    /// Each uses its model under Standard, or else its starting model. Nothing is chosen for the
    /// user: these are offered, one tap each.
    public static func alternatives(to tried: BrainSettings, in vault: Vault,
                                    available: (BrainKind) -> Bool = { _ in true }) -> [BrainSettings] {
        configured(in: vault).filter { $0 != tried.kind && available($0) }.map { kind in
            vault.brain.kind == kind ? vault.brain : BrainChoice(kind: kind).settings(ollamaHost: vault.brain.ollamaHost)
        }
    }
}

extension BrainSettings {
    /// Who proposes what this brain sends back, for `ActionValidator`. It follows the brain a
    /// feature actually used, never Standard: a cloud brain chosen for one feature keeps that
    /// feature's proposals waiting where an on-device Standard might have run them.
    public var proposer: Proposer { kind == .onDevice ? .onDeviceBrain : .cloudBrain }
}

extension BrainRouting {
    /// Why a brain couldn't answer, in words, naming the brain. Shown with the other brains that
    /// could answer instead, so the reason has to make sense on its own.
    public static func reason(_ error: Error, brain: BrainSettings) -> String {
        let name = brain.kind.noun
        switch error {
        case BrainError.missingAPIKey:
            return "\(name) has no key on this device. Add one in Settings, AI."
        case BrainError.badHost:
            return "Ollama has no address. Add it in Settings, AI."
        case BrainError.onDeviceHasNoRequest, BrainError.privateCloudHasNoRequest:
            return "\(name) couldn't be asked."
        case BrainError.declined:
            return "\(name) chose not to answer that one. Put it another way, or ask another AI."
        case BrainError.unreadableResponse(let detail):
            return "\(name) couldn't answer: \(detail)"
        case BrainError.provider(let status, _):
            switch status {
            case 401, 403: return "\(name) refused the key. Check it in Settings, AI."
            case 404: return "\(name) doesn't offer the model \(brain.model)."
            case 429: return "\(name) is busy or the key has run out of credit. Try again later."
            default: return "\(name) answered with an error (\(status))."
            }
        case NetworkGuardError.hostNotAllowed, NetworkGuardError.noHost:
            return "\(name) isn't switched on, so nothing was sent."
        case is URLError where brain.kind == .ollama:
            return "\(name) can't be reached, so nothing was answered. \(HostName.problem(with: brain.ollamaHost) ?? HostName.unreachable(brain.ollamaHost))"
        case let error as URLError:
            return error.code == .timedOut ? "\(name) took too long to answer." : "\(name) can't be reached. Check the connection."
        default:
            // An error with no words of its own is only a type and a number.
            let words = (error as? LocalizedError)?.errorDescription ?? (error as NSError).userInfo[NSLocalizedDescriptionKey] as? String
            if let words, !isOnlyANumber(words) { return words }
            return "\(name) couldn't answer. Try again in a moment."
        }
    }

    /// iOS's own line for an error that says nothing, which can come as if it were the error's words:
    /// "The operation couldn't be completed. (Example.Problem error 3.)"
    private static func isOnlyANumber(_ words: String) -> Bool {
        words.range(of: #"\([A-Za-z0-9_.]+ error -?[0-9]+\.\)$"#, options: .regularExpression) != nil
    }
}
