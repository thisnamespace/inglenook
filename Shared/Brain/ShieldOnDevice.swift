import Foundation
import InglenookCore
#if canImport(FoundationModels)
import FoundationModels
#endif

// Step 2 of web search's shield: Apple's on-device model removes or generalises anything personal
// plain code couldn't know about, such as other names, schools, workplaces and health details.
// Nothing leaves the device here. It only points at the words: plain code takes them out and checks
// the result again (`WebSearchShield.clean`), so it can never add a word. The Mac tool in scripts/shield/eval
// runs this same file over the invented requests to measure what it misses.

#if canImport(FoundationModels)
@available(iOS 26.0, macOS 26.0, *)
@Generable(description: "The personal details in a web search, each copied exactly from it")
struct GuidedShield {
    @Guide(description: "Names of private people, such as Karen or Mr Patel. Not \"my child\", \"a relative\" or \"someone\", and not famous people or brands.", .maximumCount(4))
    var personNames: [String]

    @Guide(description: "The names of particular schools, nurseries, colleges and clubs, such as Oakfield Primary or Kirkstall Harriers. Not a kind of club or group, such as a cycling club or a baby group.", .maximumCount(3))
    var schools: [String]

    @Guide(description: "The employer or workplace of someone in the search, such as the company, hospital or council they work for. Not shops or brands they buy from.", .maximumCount(3))
    var workplaces: [String]

    @Guide(description: "Health conditions, illnesses, disabilities, injuries, pregnancy and medicines, such as ADHD, autism, dyslexia, epilepsy, anxiety, coeliac, a nut allergy, asthma, a broken arm or insulin, even in autism friendly or coeliac friendly. Only the condition, never the product or service it is for.", .maximumCount(4))
    var health: [String]

    var found: [ShieldFinding] {
        personNames.map { ShieldFinding($0, .otherName) } + schools.map { ShieldFinding($0, .school) }
            + workplaces.map { ShieldFinding($0, .workplace) } + health.map { ShieldFinding($0, .health) }
    }
}

@available(iOS 26.0, macOS 26.0, *)
@Generable(description: "Whether a question needs a web search")
struct GuidedNeed {
    @Guide(description: "web if it needs current information from the internet; followUp if it changes or narrows the last web search; device if Inglenook can answer it from the family's own calendar, reminders, lists, meals, people, weather, maps or general knowledge; unsure if it could fairly be either")
    var need: GuidedNeedKind
}

@available(iOS 26.0, macOS 26.0, *)
@Generable(description: "Where an answer comes from")
enum GuidedNeedKind {
    case web, followUp, device, unsure

    var need: WebSearchIntent.Need {
        switch self {
        case .web: .web
        case .followUp: .followUp
        case .device: .device
        case .unsure: .unsure
        }
    }
}
#endif

enum ShieldOnDevice {
    /// Instructions for deciding whether a question needs the web. The model sees only the question
    /// and the last cleaned search (Michael's decision of 25 Dec 2026).
    static let needInstructions = """
    You decide whether a question to Inglenook, a family's organiser app in the UK, needs a web search. \
    Inglenook answers on the device from the family's own calendar, reminders, shopping list, meals and \
    recipes, chores, check-ins and profiles, from Apple Weather and Apple Maps, and from general \
    knowledge such as cooking, spelling, sums and ideas. It needs the web for current information from \
    the internet: products, prices, deals, shops and their opening times, reviews, tickets, what's on, \
    news, travel disruption and local services. A short reply that narrows or changes the last web \
    search is a follow-up. A reply about the family's own day is device, even after a web search. \
    Never answer the question.
    """

    /// Step 2 of deciding whether to search, for `WebSearchIntent.decide`, or nil without the model.
    static var need: (@Sendable (String, String?) async throws -> WebSearchIntent.Need)? {
        guard isAvailable else { return nil }
        return { @Sendable question, lastSearch in try await need(question, lastSearch: lastSearch) }
    }

    static func need(_ question: String, lastSearch: String?) async throws -> WebSearchIntent.Need {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            // A new session each time, so nothing from one question is in the next.
            let session = OnDeviceModel.session(instructions: needInstructions)
            var prompt = "Question: " + question
            if let lastSearch { prompt += "\nLast web search: " + lastSearch }
            let response = try await session.respond(to: prompt, generating: GuidedNeed.self,
                                                     options: GenerationOptions(sampling: .greedy))
            return response.content.need.need
        }
        #endif
        throw BrainError.unreadableResponse(OnDeviceStatus.deviceNotEligible.message)
    }

    /// True when Apple's on-device model can run now. Without it Inglenook's own check
    /// takes its place for the person's own words (`ShieldStandIn`).
    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    /// Step 2 for `WebSearchShield.clean`, or nil when the model isn't available.
    static var step: (@Sendable (String) async throws -> ShieldModelResult)? {
        guard isAvailable else { return nil }
        return { @Sendable text in try await clean(text) }
    }

    /// Step 2 of the shield for a cloud brain's request (`CloudShield`), or nil when the model isn't available.
    static var cloudStep: (@Sendable (String) async throws -> ShieldModelResult)? {
        guard isAvailable else { return nil }
        return { @Sendable text in
            try await clean(text, instructions: CloudShield.modelInstructions, prompt: "Message to check: ")
        }
    }

    static func clean(_ text: String, instructions: String = WebSearchShield.modelInstructions,
                      prompt: String = "Search to check: ") async throws -> ShieldModelResult {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            // A new session each time, so nothing from one search is in the next.
            let session = OnDeviceModel.session(instructions: instructions)
            do {
                // Greedy, so the same search is always cleaned the same way.
                let response = try await session.respond(to: prompt + text, generating: GuidedShield.self,
                                                         options: GenerationOptions(sampling: .greedy))
                return ShieldModelResult(found: response.content.found)
            } catch {
                try Task.checkCancellation()
                // Apple stops the form for ordinary words too, and would stop the same words every time. The same model is
                // asked for a plain list, and a list that can't be read is a check that failed.
                let reader = OnDeviceModel.reader(instructions: instructions + "\n" + ShieldPlainRead.howToAnswer)
                let reply = try await reader.respond(to: prompt + text, options: GenerationOptions(sampling: .greedy)).content
                guard let result = ShieldPlainRead.found(in: reply, of: text) else { throw error }
                return result
            }
        }
        #endif
        throw BrainError.unreadableResponse(OnDeviceStatus.deviceNotEligible.message)
    }
}
