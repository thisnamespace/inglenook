import Foundation

/// The sentence under the thread in Ask. It says what happened on the last turn, never which brain
/// is chosen: with Claude chosen and no key, nothing was sent, so it says so (the promise in
/// AGENTS.md, and rule 1: every send is listed in the Sent log).
public enum AskFooterWords {
    /// How far the last turn got.
    public enum Outcome: Sendable, Equatable {
        /// Nothing has been asked in this conversation.
        case notAsked
        /// The question is with the brain and no answer has come yet.
        case asking
        case answered
        /// The turn failed: no key, a send that was declined, or a brain that gave no answer.
        case failed
    }

    /// What happened, as the app saw it.
    public struct Happened: Sendable, Equatable {
        /// The brain the turn went to, or the one a first question would go to.
        public var brain: BrainKind
        public var outcome: Outcome
        /// The host a request was started to. Nil when no request was made, whatever the brain.
        public var sentTo: String?
        /// The hosts this brain's requests go to. The footer says the place in words, never these.
        public var hosts: [String]
        /// False when the brain can't be asked as things stand, such as Claude with no key.
        public var ready: Bool
        /// The sources whose items went with the question, by name. Nil when that isn't known,
        /// as for a turn put back after a lock.
        public var sources: [String]?

        public init(brain: BrainKind, outcome: Outcome, sentTo: String? = nil, hosts: [String] = [],
                    ready: Bool = true, sources: [String]? = nil) {
            self.brain = brain
            self.outcome = outcome
            self.sentTo = sentTo
            self.hosts = hosts
            self.ready = ready
            self.sources = sources
        }
    }

    public struct Words: Sendable, Equatable {
        public var text: String
        /// True when a send was made and is in the Sent log, so the screen may link to it.
        public var listedInSentLog: Bool

        public init(text: String, listedInSentLog: Bool) {
            self.text = text
            self.listedInSentLog = listedInSentLog
        }
    }

    /// The brain as a noun in a sentence.
    public static func noun(_ kind: BrainKind) -> String {
        kind.noun
    }

    public static func words(_ happened: Happened) -> Words {
        let brain = happened.brain
        let name = noun(brain)
        // Apple's on-device brain makes no request, whatever came of the turn.
        if brain == .onDevice {
            switch happened.outcome {
            case .notAsked, .asking:
                return Words(text: "\(name) answers on this device. Nothing is sent anywhere.", listedInSentLog: false)
            case .answered:
                return Words(text: "Answered on this device by \(name). Nothing left this device.", listedInSentLog: false)
            case .failed:
                return Words(text: "\(name) didn't answer. Nothing left this device.", listedInSentLog: false)
            }
        }

        // In words, never a host: a footer may hyphenate one into a different address (Michael's
        // answer 97, 27 Dec 2026). The host is on the answer's own line, "Leaves this device".
        let destination = brain == .privateCloud
            ? "Apple's servers, which Apple says keep nothing"
            : BrainSends.inWords(brain)
        let keeps = ConsentBook.keepsInBrief(brain).map { " " + $0 } ?? ""
        switch happened.outcome {
        case .notAsked:
            guard happened.ready else {
                return Words(text: "Nothing has been sent. \(name) isn't set up on this device, so a question can't go to it yet.",
                             listedInSentLog: false)
            }
            return Words(text: "Nothing has been sent. A question goes to \(name) with only the sources you've shared with cloud brains, at \(destination).\(keeps)",
                         listedInSentLog: false)
        case .asking:
            return Words(text: "Asking \(name). Your question and only the sources you've shared with cloud brains go to \(destination).",
                         listedInSentLog: false)
        case .answered:
            guard happened.sentTo != nil else {
                // An answer with no request behind it, which only a brain on this device gives.
                return Words(text: "Answered on this device. Nothing left this device.", listedInSentLog: false)
            }
            return Words(text: "Answered by \(name). \(whatWent(happened.sources)) went to \(destination).\(keeps) The send is in the Sent log, without the text.",
                         listedInSentLog: true)
        case .failed:
            guard happened.sentTo != nil else {
                return Words(text: "Nothing was sent. \(name) didn't answer, and your question stayed on this device.",
                             listedInSentLog: false)
            }
            // A request that was started may have arrived before it failed, so this never says nothing went.
            return Words(text: "\(name) didn't answer. Your question was on its way to \(destination) when that failed, so it may have arrived.\(keeps)",
                         listedInSentLog: false)
        }
    }

    /// "Your question and what you share with cloud brains from Calendars and Reminders".
    private static func whatWent(_ sources: [String]?) -> String {
        guard let sources else { return "Your question and only the sources you've shared with cloud brains" }
        guard !sources.isEmpty else { return "Your question, and nothing from your sources," }
        // Joined by hand: `ListFormatter` is not in Foundation on Linux.
        let list = sources.count > 1
            ? sources.dropLast().joined(separator: ", ") + " and " + sources[sources.count - 1]
            : sources[0]
        return "Your question and what you share with cloud brains from \(list)"
    }
}

/// What Ask says when `ActionValidator` refuses a change. The validator decides (rule 4); these are
/// only the words, so a refused change never sits under the brain claiming it was made.
public enum RefusedChangeWords {
    /// The reply to show. When every change the brain proposed was refused, its own words ("Adding
    /// it now.") are replaced, since nothing was changed. When some were made or wait for a tap,
    /// its words stay and each refusal is listed under them.
    public static func reply(_ reply: String, refused: Int, madeOrWaiting: Int) -> String {
        guard refused > 0, madeOrWaiting == 0 else { return reply }
        return refused == 1
            ? "That change wasn't made. The reason is below."
            : "Those changes weren't made. The reasons are below."
    }

    /// The row under the answer: what was refused and, when a grant is why, how to allow it.
    /// - Parameter source: the source whose grant refused it. Nil when the reason is not a grant.
    public static func row(reason: String, source: ConnectorID?, policy: AccessPolicy) -> String {
        guard let source else { return "Not done: \(reason)" }
        let manifest = ConnectorManifest.manifest(for: source)
        let name = manifest.name
        let access = policy.grant(for: source).access
        // The source's own words for its levels: Shortcuts is Off or On, Calendars is Read only.
        if access < .readWrite, let most = manifest.accessChoices.max(), most > access {
            return "Not done. \(name) is set to \(manifest.label(for: access)). To allow this, set it to \(manifest.label(for: most)) in Settings, Connections."
        }
        return "Not done: \(reason). To allow this, change it in Settings, Connections, \(name)."
    }

    /// The source whose screen in Settings changes this refusal, if a grant is why it was refused.
    public static func source(refusing action: ProposedAction, policy: AccessPolicy) -> ConnectorID? {
        guard let tool = ToolDescriptor.descriptor(action.tool) else { return nil }
        if !policy.allows(tool.effect, on: tool.connector) { return tool.connector }
        if tool.effect == .write, !tool.learns, policy.grant(for: tool.connector).approval(for: tool.id) == .never {
            return tool.connector
        }
        return nil
    }
}

/// An answer as it is read out, by hands-free or with Read answers aloud on. A change waiting for
/// a tap is said too, so someone listening, not looking, knows the screen is waiting for them.
public enum SpokenAnswer {
    /// - Parameter waiting: how many changes this answer proposed that wait for Confirm.
    public static func words(_ reply: String, waiting: Int) -> String {
        // An empty reply is spoken, so a hands-free conversation still hears it end and listens again.
        let said = reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "No answer." : reply
        switch waiting {
        case ..<1: return said
        case 1: return said + " One change is waiting for your tap on the screen."
        default: return said + " \(waiting) changes are waiting for your tap on the screen."
        }
    }
}
