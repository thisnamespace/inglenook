import Foundation
import Testing
@testable import InglenookCore

/// A brain for each feature: Standard unless the user chose otherwise, and what each brain sees
/// and may do follows the brain the feature used. Invented names only (rule 7).
@Suite("Brain for each feature")
struct BrainRoutingTests {
    static func vault(standard: BrainKind = .onDevice) -> Vault {
        var vault = Vault(brain: BrainSettings(kind: standard))
        vault.setBrainKey("sk-invented", for: .claude)
        return vault
    }

    @Test func anOlderVaultUsesStandardForEveryFeature() throws {
        // A vault saved before features had brains: no brainChoices key at all.
        let old = #"{"version":1,"brain":{"kind":"claude","model":"claude-sonnet-5-5","ollamaHost":""}}"#
        let vault = try JSONDecoder().decode(Vault.self, from: Data(old.utf8))
        #expect(vault.brainChoices.isEmpty)
        for feature in BrainFeature.allCases {
            #expect(vault.brain(for: feature) == vault.brain)
            #expect(vault.brainChoice(for: feature) == nil)
        }
    }

    /// The AI that is standard today is on the list once, as Standard.
    @Test func theStandardIsListedOnce() {
        let vault = Self.vault(), name = BrainKind.onDevice.name
        for feature in BrainFeature.allCases {
            let own = BrainRouting.ownChoices(for: feature, in: vault)
            let rows = [BrainRouting.standardRow(in: vault)] + own.map { BrainRouting.ownRow($0, in: vault) }
            #expect(rows.filter { $0.contains(name) } == ["Standard, now \(name)"])
            #expect(!own.isEmpty && Set(rows).count == rows.count)
        }
        // With Claude standard, Apple's can be chosen, and the model that is standard isn't offered again.
        let claude = Self.vault(standard: .claude)
        let offered = BrainRouting.ownChoices(for: .ask, in: claude)
        #expect(offered.contains(BrainChoice(kind: .onDevice)) && !offered.contains { $0.kind == .claude && $0.model == claude.brain.model })
    }

    /// Chosen for a feature and standard as well, it is on the list twice, so each row says how it differs, and no two read the same.
    @Test func theStandardAndTheSameOneChosenReadApart() {
        var vault = Self.vault()
        vault.setBrain(BrainChoice(kind: .onDevice), for: .capture)
        let rows = [BrainRouting.standardRow(in: vault)] + BrainRouting.ownChoices(for: .capture, in: vault).map { BrainRouting.ownRow($0, in: vault) }
        let name = BrainKind.onDevice.name
        #expect(rows.first == "Standard, now \(name)")
        #expect(rows.contains("Always \(name)") && !rows.contains(name))
        #expect(Set(rows).count == rows.count)
        #expect(rows.filter { $0.hasPrefix("Always") }.count == 1)
        let names = BrainFeature.allCases.map(\.name)
        #expect(!names.contains(SettingsPlace.skills.title), "Skills is the page of them")
    }

    @Test func aChoiceWinsForItsFeatureOnly() {
        var vault = Self.vault()
        vault.setBrain(BrainChoice(kind: .claude), for: .capture)
        #expect(vault.brain(for: .capture).kind == .claude)
        for feature in BrainFeature.allCases where feature != .capture {
            #expect(vault.brain(for: feature) == .onDevice)
        }
        vault.setBrain(nil, for: .capture)
        #expect(vault.brain(for: .capture) == .onDevice)
    }

    @Test func choicesSurviveSavingAndOpening() throws {
        var vault = Self.vault()
        vault.setBrain(BrainChoice(kind: .claude, model: "claude-opus-5"), for: .mealIdeas)
        vault.setBrain(BrainChoice(kind: .privateCloud), for: .breakDown)
        let opened = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(opened.brainChoice(for: .mealIdeas) == BrainChoice(kind: .claude, model: "claude-opus-5"))
        #expect(opened.brain(for: .breakDown).kind == .privateCloud)
        #expect(opened == vault)
    }

    @Test func aChoiceFromANewerBuildIsDroppedNotTheVault() throws {
        let newer = #"{"brainChoices":{"capture":{"kind":"claude","model":"m"},"teleport":{"kind":"claude","model":"m"},"ask":{"kind":"robot","model":"m"}}}"#
        let vault = try JSONDecoder().decode(Vault.self, from: Data(newer.utf8))
        #expect(vault.brainChoice(for: .capture)?.kind == .claude)
        #expect(vault.brainChoice(for: .ask) == nil)
        #expect(vault.brainChoices.count == 1)
    }

    @Test func ollamaChosenForAFeatureUsesTheAddressUnderStandard() {
        var vault = Vault(brain: BrainSettings(kind: .onDevice, ollamaHost: "192.168.1.20:11434"))
        vault.setBrain(BrainChoice(kind: .ollama), for: .sitWithMe)
        #expect(vault.brain(for: .sitWithMe).hosts == ["192.168.1.20"])
    }

    @Test func theNetworkGuardAllowsEveryBrainInUseAndASendOnlyItsOwn() {
        var vault = Self.vault()
        vault.setBrainKey("sk-invented", for: .openAI)
        #expect(vault.networkGuard.allowedHosts.isEmpty)
        vault.setBrain(BrainChoice(kind: .claude), for: .capture)
        vault.setBrain(BrainChoice(kind: .openAI), for: .mealIdeas)
        #expect(vault.networkGuard.allowedHosts == ["api.anthropic.com", "api.openai.com"])
        let capture = vault.networkGuard(sendingTo: vault.brain(for: .capture))
        #expect(capture.allowedHosts == ["api.anthropic.com"])
        #expect(throws: NetworkGuardError.hostNotAllowed("api.openai.com")) {
            try capture.check(URL(string: "https://api.openai.com/v1/chat/completions")!)
        }
    }

    @Test func consentFollowsTheFeaturesBrainAndIsKeptPerBrain() throws {
        var vault = Self.vault()
        var policy = AccessPolicy()
        policy.set(Grant(access: .read, cloudVisibility: .summary), for: .calendar)
        vault.policy = policy
        vault.setBrain(BrainChoice(kind: .claude), for: .capture)
        // Ask stays on the device and never asks; Capture's brain does.
        #expect(!vault.needsCloudConsent(for: vault.brain(for: .ask)))
        #expect(vault.needsCloudConsent(for: vault.brain(for: .capture)))
        let summary = try #require(ConsentBook.summary(policy: vault.policy, settings: vault.brain(for: .capture)))
        #expect(summary.recipient == "Anthropic")
        vault.agree(to: summary)
        // Agreeing once covers every feature that uses Claude.
        vault.setBrain(BrainChoice(kind: .claude, model: "claude-opus-5"), for: .skills)
        #expect(!vault.needsCloudConsent(for: vault.brain(for: .skills)))
    }

    @Test func onlyABrainOnYourKeySeesUpToItsOwnKeyCeiling() {
        var policy = AccessPolicy()
        policy.set(Grant(access: .read, cloudVisibility: .full), for: .checkIns)
        let items = [ContextItem(id: "c1", source: .checkIns, title: "Fed the fish", detail: "Ran late after school")]
        var vault = Self.vault()
        vault.policy = policy
        vault.setBrain(BrainChoice(kind: .claude), for: .checkInSuggestions)
        vault.setBrain(BrainChoice(kind: .ollama), for: .sitWithMe)
        vault.setBrain(BrainChoice(kind: .privateCloud), for: .mealIdeas)
        let claude = ContextGate.filter(items, policy: policy, brain: vault.brain(for: .checkInSuggestions).kind)
        #expect(claude.first?.detail == "Ran late after school")
        for feature in [BrainFeature.sitWithMe, .mealIdeas] {
            let shown = ContextGate.filter(items, policy: policy, brain: vault.brain(for: feature).kind)
            #expect(shown.first?.detail == nil)
        }
    }

    @Test func theProposerIsTheFeaturesBrainSoACloudChoiceCantLiftALimit() {
        var policy = AccessPolicy()
        let tell = Dictionary(uniqueKeysWithValues: ToolDescriptor.all.filter { $0.connector == .calendar }.map { ($0.id, Approval.allowAndTell) })
        policy.set(Grant(access: .readWrite, cloudVisibility: .full, approvals: tell), for: .calendar)
        var vault = Self.vault()
        vault.policy = policy
        vault.setBrain(BrainChoice(kind: .claude), for: .breakDown)
        let add = ProposedAction(tool: "calendar.create", arguments: ["title": "Swimming", "start": "2027-01-05T17:00:00Z"])
        #expect(ActionValidator.decide(add, policy: policy, from: vault.brain(for: .ask).proposer) == .runAndTell)
        // The same change from Claude, chosen for Break this down, waits: cloud brains may not act here.
        #expect(ActionValidator.decide(add, policy: policy, from: vault.brain(for: .breakDown).proposer) == .needsConfirmation)
        // A delete waits whichever brain proposed it.
        let delete = ProposedAction(tool: "calendar.delete", arguments: ["eventID": "e1"])
        for feature in BrainFeature.allCases {
            #expect(ActionValidator.decide(delete, policy: policy, from: vault.brain(for: feature).proposer) == .needsConfirmation)
        }
    }

    @Test func onlyBrainsSetUpAreOffered() {
        var vault = Vault()
        #expect(BrainRouting.configured(in: vault) == [.onDevice, .privateCloud])
        vault.setBrainKey("sk-invented", for: .gemini)
        vault.brain.ollamaHost = "192.168.1.20:11434"
        #expect(BrainRouting.configured(in: vault) == [.onDevice, .privateCloud, .gemini, .ollama])
        let offered = BrainRouting.choices(in: vault) { $0 != .privateCloud }
        #expect(offered.map(\.kind).reduce(into: [BrainKind]()) { if $0.last != $1 { $0.append($1) } } == [.onDevice, .gemini, .ollama])
    }

    @Test func aModelsIdentifierReadsAsWords() {
        #expect(BrainRouting.readable("claude-opus-5-5-20270101") == "Claude Opus 5.5")
        #expect(BrainRouting.readable("gpt-6.2-sol") == "GPT 6.2 Sol")
        #expect(BrainRouting.readable("gemini-flash-latest") == "Gemini Flash Latest")
        #expect(BrainRouting.shortLabel(BrainChoice(kind: .claude), in: Vault()) == "Claude")
    }

    @Test func aBrainWithSeveralModelsOffersEach() {
        var vault = Self.vault(standard: .claude)
        vault.brain.model = "claude-opus-5"
        // The three sizes first, then the one in use.
        #expect(BrainRouting.models(for: .claude, in: vault) == ["claude-haiku-5-5", "claude-sonnet-5-6", "claude-opus-5-6", "claude-opus-5"])
        vault.setOfferedModels(["claude-haiku-5", "claude-opus-5"], for: .claude)
        #expect(BrainRouting.models(for: .claude, in: vault) == ["claude-opus-5", "claude-haiku-5"], "The key isn't offered the rest")
        #expect(BrainRouting.label(BrainChoice(kind: .claude, model: "claude-haiku-5"), in: vault) == "Claude Haiku 5")
        #expect(BrainRouting.label(BrainChoice(kind: .onDevice), in: vault) == "Apple's on-device AI")
        // The chip in Ask's box has room for a word or two.
        #expect(BrainRouting.shortLabel(BrainChoice(kind: .claude, model: "claude-haiku-5"), in: vault) == "Claude Haiku 5")
        #expect(BrainRouting.shortLabel(BrainChoice(kind: .onDevice), in: vault) == "On device")
        // Removing the key forgets the models it listed.
        vault.setBrainKey(nil, for: .claude)
        #expect(vault.offeredModels(for: .claude).isEmpty)
    }

    /// One word for each thing: in a sentence the on-device brain is a noun, and a name kept
    /// before that (with a learned fact, a trial or a change made without asking) still reads as one.
    @Test func aBrainReadsAsANounInASentenceWhateverWasKept() {
        #expect(BrainKind.onDevice.noun == "Apple's on-device AI")
        #expect(BrainKind.claude.noun == BrainKind.claude.name)
        for kind in BrainKind.allCases { #expect(!kind.noun.lowercased().contains("model")) }
        for kept in ["On this device (Apple)", "Apple's model on this device", "Apple's on-device model", "Apple's on-device brain",
                     "Apple's on-device AI"] {
            #expect(BrainKind.inSentence(kept) == "Apple's on-device AI")
        }
        #expect(BrainKind.inSentence("Claude (Anthropic)") == "Claude (Anthropic)")
        // Not a brain's name: a pasted answer is kept as "Claude".
        #expect(BrainKind.inSentence("Claude") == "Claude")
        let fact = ProfileTag(text: "Likes swimming", source: .ask, learnedBy: "On this device (Apple)")
        #expect(fact.provenance == "Learned from a question in the conversation, by Apple's on-device AI")
    }

    @Test func theOtherBrainsAreOfferedWhenOneCantAnswer() {
        var vault = Self.vault(standard: .claude)
        vault.brain.model = "claude-opus-5"
        vault.setBrainKey("sk-invented", for: .openAI)
        let tried = BrainSettings(kind: .openAI)
        let offered = BrainRouting.alternatives(to: tried, in: vault) { $0 != .privateCloud }
        #expect(offered.map(\.kind) == [.onDevice, .claude])
        // Standard's own model, not a starting one.
        #expect(offered.last?.model == "claude-opus-5")
        #expect(!offered.contains { $0.kind == .openAI })
    }

    @Test func everyFeatureHasWords() {
        for feature in BrainFeature.allCases {
            #expect(!feature.name.isEmpty)
            #expect(!feature.purpose.isEmpty)
        }
        #expect(BrainFeature.allCases.filter(\.answersInAsk) == [.ask, .breakDown, .checkInSuggestions, .mealIdeas])
    }

    @Test func whyABrainCantAnswerNamesIt() {
        let claude = BrainSettings(kind: .claude)
        #expect(BrainRouting.reason(BrainError.missingAPIKey, brain: claude) == "Claude (Anthropic) has no key on this device. Add one in Settings, AI.")
        #expect(BrainRouting.reason(BrainError.provider(status: 401, message: ""), brain: claude).contains("refused the key"))
        #expect(BrainRouting.reason(BrainError.provider(status: 404, message: ""), brain: claude).contains(claude.model))
        #expect(BrainRouting.reason(NetworkGuardError.hostNotAllowed("api.anthropic.com"), brain: claude).contains("nothing was sent"))
        #expect(BrainRouting.reason(URLError(.notConnectedToInternet), brain: claude) == "Claude (Anthropic) can't be reached. Check the connection.")
    }

    /// An error that says why is told in its own words. One that is only a type and a number is told in plain ones.
    @Test func anErrorWithNoWordsIsToldInPlainOnes() {
        struct Silent: Error {}
        struct Spoken: LocalizedError { var errorDescription: String? { "The model is still arriving." } }
        let onDevice = BrainSettings(kind: .onDevice)
        #expect(BrainRouting.reason(Spoken(), brain: onDevice) == "The model is still arriving.")
        let numbered = NSError(domain: "ModelManagerServices.ModelManagerError", code: 1019)
        // The system's line for one, handed over as if it were what the error says.
        let line = "The operation couldn\u{2019}t be completed. (ModelManagerServices.ModelManagerError error 1019.)"
        struct Numbered: LocalizedError { let errorDescription: String? }
        let worded = NSError(domain: "Example", code: 1, userInfo: [NSLocalizedDescriptionKey: line])
        let errors: [Error] = [Silent(), numbered, Numbered(errorDescription: line), worded]
        for error in errors {
            #expect(BrainRouting.reason(error, brain: onDevice) == "\(BrainKind.onDevice.noun) couldn't answer. Try again in a moment.")
        }
        let told = NSError(domain: "Example", code: 1, userInfo: [NSLocalizedDescriptionKey: "There is no room for it."])
        #expect(BrainRouting.reason(told, brain: onDevice) == "There is no room for it.")
    }

    @Test func mealIdeasAskForTheEmptyDaysAndProposeEachForATap() throws {
        let prompt = try #require(MealIdeas.prompt(days: ["2027-01-04", "2027-01-05", "2027-01-10"]))
        #expect(prompt.contains("from 2027-01-04 to 2027-01-10"))
        #expect(prompt.contains(MealProposal.planTool))
        #expect(MealIdeas.prompt(days: []) == nil)
    }
}
