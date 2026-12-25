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

#endif

enum ShieldOnDevice {
    /// True when Apple's on-device model can run now. Without it a search doesn't go unless you say
    /// "search anyway".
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

    static func clean(_ text: String) async throws -> ShieldModelResult {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            // A new session each time, so nothing from one search is in the next.
            let session = LanguageModelSession(instructions: WebSearchShield.modelInstructions)
            // Greedy, so the same search is always cleaned the same way.
            let response = try await session.respond(to: "Search to check: " + text, generating: GuidedShield.self,
                                                     options: GenerationOptions(sampling: .greedy))
            return ShieldModelResult(found: response.content.found)
        }
        #endif
        throw BrainError.unreadableResponse(OnDeviceStatus.deviceNotEligible.message)
    }
}
