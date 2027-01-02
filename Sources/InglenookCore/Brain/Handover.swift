import Foundation

/// "Continue in Claude": the conversation in Ask, written out as plain text for the user to share
/// into the Claude app (roadmap 2.8). The Claude app is treated as a cloud brain (rule 8's spirit):
/// it gets each source at its cloud visibility, never Gmail, and Inglenook's earlier answers only
/// when they were themselves worked out by a cloud brain under the same access settings.
public struct Handover: Sendable, Equatable {
    /// Exactly what the share sheet gets. The user sees all of it before sharing.
    public let text: String
    /// The sources whose items are in `text`, for the Sent log. No contents.
    public let sources: [ConnectorID]
    /// False when Inglenook's earlier answers were left out, because a brain on this device wrote
    /// them and may have used more than cloud brains are allowed to see.
    public let includesAnswers: Bool
    /// What the shield took out, shown above the text.
    public private(set) var removed: [ShieldDetail] = []
    /// Each label in `text` with the words it stands for, to put back in the answer that is pasted.
    /// Never shared.
    public private(set) var labels: [String: String] = [:]

    /// The hand-over once the shield has been through the question, the conversation and the context,
    /// as every cloud request's words are. Throws, with nothing to share, when a step fails.
    /// - Parameter questionTyped: the user typed or said the question in Ask, so a price in it stays
    ///   (`CloudWords.questionTyped`).
    public static func make(question: String, conversation: Conversation, context: [ContextItem], policy: AccessPolicy,
                            shield: CloudShield, questionTyped: Bool = false,
                            model: (@Sendable (String) async throws -> ShieldModelResult)?) async throws -> Handover {
        // Cut to what a cloud brain may see first, so nothing it may not see reaches the shield's note.
        let visible = shared(context, policy: policy)
        // The turns with Apple Health's figures never go, whoever answered them.
        let conversation = conversation.withoutHealth
        let turns = conversation.turns
        let clean = try await shield.clean(CloudWords(question: question.trimmingCharacters(in: .whitespacesAndNewlines), items: visible,
                                                      history: turns, questionTyped: questionTyped), model: model)
        // A turn that held only a security code is left out, so the answers no longer pair up and none go.
        var texts = clean.words.history.map(\.text)
        // Once answered, the question is also the last thing said, and goes the same way both times.
        let asked = question.trimmingCharacters(in: .whitespacesAndNewlines)
        if questionTyped, texts.count == turns.count, let last = turns.lastIndex(where: { $0.role == .user }), turns[last].text == asked {
            texts[last] = clean.words.question
        }
        let kept = texts.count == turns.count ? conversation.withTexts(texts) : Conversation()
        var handover = make(question: clean.words.question, conversation: kept, context: clean.words.items, policy: policy, note: clean.note)
        handover.removed = clean.removed
        handover.labels = clean.labels
        return handover
    }

    /// Gmail never leaves the device for a brain. Its manifest caps it at Nothing already; this is
    /// the same rule again, so a future cap change can't put mail into a hand-over by itself.
    /// The Claude app isn't on the user's key, so it gets the standard limits.
    private static func shared(_ context: [ContextItem], policy: AccessPolicy) -> [ContextItem] {
        ContextGate.filter(context, policy: policy, leavesDevice: true, yourKey: false).filter { $0.source != .gmail }
    }

    /// - Parameters:
    ///   - question: the latest question in Ask.
    ///   - conversation: the conversation so far.
    ///   - context: everything Inglenook can read; cut here to what a cloud brain may see.
    public static func make(question: String, conversation: Conversation, context: [ContextItem],
                            policy: AccessPolicy, note: String? = nil) -> Handover {
        let visible = shared(context, policy: policy)
        let conversation = conversation.withoutHealth

        // Inglenook's answers are made of what its brain read. An answer from a cloud brain under the
        // same settings only holds what Claude may see; one from Apple's model may hold more.
        let answersAllowed = conversation.brain?.leavesDevice == true && conversation.policy == policy
        let turns = conversation.turns.filter { $0.role == .user || answersAllowed }
        let leftOutAnswers = !answersAllowed && conversation.turns.contains { $0.role == .assistant }

        var parts: [String] = []
        parts.append("""
        I'm continuing a conversation from Inglenook, my family's calendar app. Please answer here. \
        Use British English and keep it brief. Only use facts from the context below; if something \
        is missing, say so.
        """)
        if let note { parts.append(note) }

        if !turns.isEmpty {
            var said = turns.map { ($0.role == .user ? "Me: " : "Inglenook: ") + $0.text }
            if leftOutAnswers {
                said.append("(Inglenook's answers are left out: they were worked out on my device and may use more than I share with cloud AI.)")
            }
            parts.append("Our conversation so far:\n" + said.joined(separator: "\n"))
        }

        // Once Inglenook has answered, the question is already the last thing I said above.
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        if turns.last(where: { $0.role == .user })?.text == question {
            parts.append("Please carry on from my last question above.")
        } else {
            parts.append("My question:\n" + question)
        }

        let lines = PromptBuilder.lines(visible)
        parts.append("Context from Inglenook (only what I share with cloud AI):\n"
                     + (lines.isEmpty ? "(nothing shared)" : lines.joined(separator: "\n")))

        parts.append(proposalInstructions(policy: policy))

        return Handover(text: parts.joined(separator: "\n\n"), sources: ContextGate.sources(of: visible),
                        includesAnswers: !leftOutAnswers)
    }

    /// Asks Claude to end with the actions in Inglenook's JSON shape, so a pasted answer can be read
    /// by plain code. Only the actions the user's grants allow are listed.
    static func proposalInstructions(policy: AccessPolicy) -> String {
        let tools = ToolDescriptor.all.filter { $0.effect == .write && policy.allows($0.effect, on: $0.connector) }
        guard !tools.isEmpty else {
            return "Inglenook can't make changes for me at the moment, so answer in words only."
        }
        let toolLines = tools.map { tool in
            let args = tool.arguments.keys.sorted().map { "\($0) (\(tool.arguments[$0]!))" }.joined(separator: ", ")
            return "- \(tool.id): \(tool.summary). Arguments: \(args)"
        }.joined(separator: "\n")
        return """
        If you suggest changes, I'll paste your answer back into Inglenook and confirm each one myself. \
        After your answer, add one JSON block like this, and leave it out if there's nothing to change:
        {"actions": [{"tool": "an id from the list", "arguments": {"name": "value"}}], "memories": ["a fact to remember"]}
        Changes Inglenook can make:
        \(toolLines)
        """
    }
}

/// Claude's answer, pasted back into Ask by the user. Read by plain code: no brain sees it.
public struct PastedAnswer: Sendable, Equatable {
    /// The answer to show in the thread, without the JSON block.
    public let reply: String
    /// What it proposes. Each is checked with `Proposer.pastedAnswer`, so every one waits for a tap.
    public let actions: [ProposedAction]

    public static func parse(_ text: String) -> PastedAnswer {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let start = trimmed.firstIndex(of: "{"), let end = trimmed.lastIndex(of: "}"), start < end,
              let decoded = [String(trimmed[start...end]), JSONScan.removingTrailingCommas(String(trimmed[start...end]))].lazy
                  .compactMap({ try? JSONDecoder().decode(BrainReply.self, from: Data($0.utf8)) }).first else {
            return PastedAnswer(reply: RawTags.removed(from: trimmed), actions: [])
        }
        var prose = trimmed[..<start] + trimmed[trimmed.index(after: end)...]
        // A JSON block is often fenced as ```json ... ```.
        for fence in ["```json", "```"] { prose = Substring(prose.replacingOccurrences(of: fence, with: "")) }
        var reply = prose.trimmingCharacters(in: .whitespacesAndNewlines)
        if reply.isEmpty { reply = decoded.reply }
        // Skills are not taken from pasted text: a skill is proposed by the brain in Inglenook.
        let actions = decoded.actions + decoded.memories.map { ProposedAction(tool: "memory.save", arguments: ["text": $0]) }
        return PastedAnswer(reply: RawTags.removed(from: reply), actions: actions)
    }
}
