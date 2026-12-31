import Foundation
import Testing
@testable import InglenookCore

/// The models someone can pick: which are offered, in what order, and by what name.
@Suite("Model names and order")
struct ModelNamesTests {
    private static func vault(_ kind: BrainKind = .claude, model: String? = nil, listing models: [String] = []) -> Vault {
        var vault = Vault(brain: BrainSettings(kind: kind, model: model))
        vault.setBrainKey("not-a-real-key", for: kind)
        vault.setOfferedModels(models, for: kind)
        return vault
    }

    // MARK: Which, and in what order

    @Test(arguments: [BrainKind.claude, .openAI, .gemini])
    func aKeyIsOfferedTheThreeSizesBeforeAnyCheck(kind: BrainKind) {
        let models = BrainRouting.models(for: kind, in: Self.vault(kind))
        #expect(Array(models.prefix(3)) == ModelSize.allCases.compactMap { ModelSizes.standard($0, kind) })
        #expect(models.contains(kind.defaultModel))
        // With no key there is nothing to pick from.
        #expect(BrainRouting.models(for: kind, in: Vault()) == [kind.defaultModel])
    }

    @Test func theModelInUseComesAfterTheSizesAndThenTheNewest() {
        var vault = Self.vault(model: "claude-opus-5", listing: ["claude-haiku-5-5", "claude-opus-4-8", "claude-opus-5", "claude-opus-5-6", "claude-sonnet-5-6",
                                                                "claude-sonnet-5-5"])
        let sizes = ["claude-haiku-5-5", "claude-sonnet-5-6", "claude-opus-5-6"]
        #expect(BrainRouting.models(for: .claude, in: vault) == sizes + ["claude-opus-5", "claude-sonnet-5-5", "claude-opus-4-8"])
        // One in use that is one of the three isn't there twice.
        vault.brain.model = "claude-opus-5-6"
        #expect(BrainRouting.models(for: .claude, in: vault) == sizes + ["claude-sonnet-5-5", "claude-opus-5", "claude-opus-4-8"])
    }

    @Test func aModelTheKeyCannotHaveIsLeftOutUnlessItIsInUse() {
        let listed = Self.vault(listing: ["claude-haiku-5-5-20261201", "claude-sonnet-5-6"])
        #expect(BrainRouting.models(for: .claude, in: listed) == ["claude-haiku-5-5", "claude-sonnet-5-6", "claude-haiku-5-5-20261201"])
        var refused = Self.vault()
        refused.sizing.noteMissing("claude-opus-5-6", .claude)
        #expect(BrainRouting.models(for: .claude, in: refused) == ["claude-haiku-5-5", "claude-sonnet-5-6"])
        refused.brain.model = "claude-opus-5-6"
        #expect(BrainRouting.models(for: .claude, in: refused).last == "claude-opus-5-6")
    }

    @Test func aBrainWithNothingPickedGoesByItsUsualModel() {
        let vault = Self.vault(model: "claude-opus-5")
        #expect(BrainRouting.usualModel(.claude, in: vault) == "claude-opus-5")
        #expect(BrainRouting.usualModel(.openAI, in: vault) == BrainKind.openAI.defaultModel)
    }

    @Test func newestFirstWhateverTheCompanyCallsThem() {
        let gpt = BrainRouting.newestFirst(["gpt-4o", "gpt-4o-2024-08-06", "gpt-6-luna", "chat-latest", "gpt-6.2-sol", "gpt-4o-2024-11-20", "gpt-5.4-mini"])
        #expect(gpt == ["gpt-6.2-sol", "gpt-6-luna", "gpt-5.4-mini", "gpt-4o", "gpt-4o-2024-11-20", "gpt-4o-2024-08-06", "chat-latest"])
        let claude = BrainRouting.newestFirst(["claude-3-5-haiku-20241022", "claude-opus-4-8", "claude-opus-5", "claude-opus-5-6"])
        #expect(claude == ["claude-opus-5-6", "claude-opus-5", "claude-opus-4-8", "claude-3-5-haiku-20241022"])
    }

    /// Only so many are kept, so the ones let go have to be the oldest.
    @Test func aLongListKeepsTheNewest() throws {
        let ids = (0..<80).map { "gpt-4.\($0 % 10)-old\($0)" } + ["gpt-6.2-sol"]
        let data = try JSONSerialization.data(withJSONObject: ["data": ids.map { ["id": $0] }])
        let vault = Self.vault(.openAI, listing: BrainKeyCheck.models(in: data, kind: .openAI))
        #expect(vault.offeredModels(for: .openAI).first == "gpt-6.2-sol")
    }

    // MARK: Names

    @Test func namesSayTheCompanyOnce() {
        let vault = Self.vault()
        let opus = BrainChoice(kind: .claude, model: "claude-opus-5-6")
        #expect(BrainRouting.label(opus, in: vault) == "Claude Opus 5.6")
        #expect(BrainRouting.row(opus, in: vault) == "Claude Opus 5.6, for hard questions")
        #expect(BrainRouting.row(BrainChoice(kind: .claude, model: "claude-opus-5"), in: vault) == "Claude Opus 5")
        #expect(BrainRouting.row(BrainChoice(kind: .claude), in: Vault()) == "Claude (Anthropic)")
        for kind in [BrainKind.claude, .openAI, .gemini] {
            for choice in BrainRouting.choices(in: Self.vault(kind)) where choice.kind == kind {
                #expect(!BrainRouting.row(choice, in: Self.vault(kind)).contains(kind.name))
            }
        }
        var home = Vault(brain: BrainSettings(kind: .ollama, model: "llama-invented:latest", ollamaHost: "192.168.1.20:11434"))
        home.setOfferedModels(["llama-invented:latest", "other:7b"], for: .ollama)
        #expect(BrainRouting.label(BrainChoice(kind: .ollama, model: "other:7b"), in: home) == "Ollama on your network, other:7b")
    }

    @Test func twoThatReadTheSameAreToldApart() {
        let names = BrainRouting.names(["claude-opus-5-5", "claude-opus-5-5-20270101", "claude-haiku-5-5-20261201"], of: .claude)
        #expect(names["claude-opus-5-5"] == "Claude Opus 5.5")
        #expect(names["claude-opus-5-5-20270101"] == "Claude Opus 5.5 (1 January 2027)")
        // Alone, its date says nothing anyone needs.
        #expect(names["claude-haiku-5-5-20261201"] == "Claude Haiku 5.5")
        let gpt = BrainRouting.names(["gpt-4o", "gpt-4o-2024-08-06", "gpt-4", "gpt-4-0613"], of: .openAI)
        #expect(gpt["gpt-4o-2024-08-06"] == "GPT 4o (6 August 2024)" && gpt["gpt-4-0613"] == "GPT 4 (0613)")
        #expect(Set(gpt.values).count == 4)
        // Nothing left out to tell them by.
        let odd = BrainRouting.names(["gpt-9-x", "GPT-9-x"], of: .openAI)
        #expect(odd["gpt-9-x"] == "gpt-9-x" && odd["GPT-9-x"] == "GPT-9-x")
        #expect(BrainRouting.readable("chatgpt-4o-latest") == "ChatGPT 4o Latest" && BrainRouting.readable("o3-mini") == "o3 Mini")
    }

    @Test func eachSizeSaysWhatItIsGoodFor() {
        #expect(Set(ModelSize.allCases.map { SizeWords.goodFor($0) }).count == 3)
        #expect(ModelSizes.size(of: "claude-haiku-5-5", .claude) == .small && ModelSizes.size(of: "claude-opus-5", .claude) == nil)
    }

    // MARK: See every model

    @Test func onlyModelsThatCanAnswerAreListed() throws {
        let ids = ["gpt-6.2-sol", "gpt-image-3", "gpt-4o-transcribe", "sora-3", "text-embedding-4", "gpt-5.2-pro", "gpt-5.2-codex", "omni-moderation-latest",
                   "davinci-002", "gpt-3.5-turbo-instruct"]
        let openAI = try JSONSerialization.data(withJSONObject: ["data": ids.map { ["id": $0] }])
        #expect(BrainKeyCheck.models(in: openAI, kind: .openAI) == ["gpt-6.2-sol"])
        let names = ["gemini-3.1-pro-preview", "gemini-3.1-flash-image", "gemini-2.5-flash-preview-tts", "gemini-robotics-er-2", "gemini-embedding-2"]
        let listed: [[String: Any]] = names.map { ["name": "models/" + $0, "supportedGenerationMethods": ["generateContent"]] }
        let gemini = try JSONSerialization.data(withJSONObject: ["models": listed])
        #expect(BrainKeyCheck.models(in: gemini, kind: .gemini) == ["gemini-3.1-pro-preview"])
        for kind in [BrainKind.claude, .openAI, .gemini] {
            #expect(BrainKeyCheck.canAnswer(kind.defaultModel, kind))
            for size in ModelSize.allCases {
                let model = try #require(ModelSizes.standard(size, kind))
                #expect(BrainKeyCheck.canAnswer(model, kind))
            }
        }
    }

    /// One picked from the list with no price Inglenook knows can be used, and a limit for the month asks first.
    @Test func aModelWithNoPriceSaysSo() throws {
        let model = "claude-someday-9", now = Date(timeIntervalSince1970: 1_800_000_000), calendar = Calendar(identifier: .gregorian)
        var vault = Self.vault(listing: [model])
        vault.setBrain(BrainChoice(kind: .claude, model: model), for: .ask)
        #expect(BrainRouting.models(for: .claude, in: vault).contains(model))
        #expect(SizeWords.price(vault.costs.price(model, kind: .claude, on: CostDay(now, calendar: calendar))).contains("not known"))
        let known = try #require(ModelPrices.price("claude-opus-5-6", kind: .claude, on: CostDay(now, calendar: calendar)))
        #expect(SizeWords.price(known) == "$4 read and $20 written, for a million tokens")
        let job = CostJob(vault.brain(for: .ask), guess: CostLimitTests.guess)
        #expect(CostGate.stop(job, book: vault.costs, now: now, calendar: calendar) == nil)
        vault.costs.setLimits(CostLimits(month: 20_000_000), for: .claude)
        #expect(CostGate.stop(job, book: vault.costs, now: now, calendar: calendar) == .noPrice(model: model))
    }
}
