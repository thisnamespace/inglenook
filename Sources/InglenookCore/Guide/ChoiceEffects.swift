import Foundation

// What each choice in the walk-through gives and what it risks (Michael, 26 Dec 2026: he wants to
// see which choices hold no risk, which hold some, and why he would accept them). As in
// `PrivacyLines`, a line must be true in every state, so anything the state can change is worked out
// from the state. No line says a choice is free of risk: it says what can't happen, or what can.

/// The kinds of effect a choice can have, each said in words and never by colour alone.
public enum ChoiceEffect: String, Sendable, CaseIterable {
    case onlyLooks
    case changesCalendar
    case changesReminders
    case leavesDevice

    public var label: String {
        switch self {
        case .onlyLooks: "Only looks"
        case .changesCalendar: "Can change your calendar"
        case .changesReminders: "Can change your reminders"
        case .leavesDevice: "Leaves this device"
        }
    }
}

/// What is said under a choice, after the line on what it gives: its effects, then what it risks.
public struct ChoiceNote: Sendable, Equatable {
    public var effects: [ChoiceEffect]
    public var risk: String

    public init(effects: [ChoiceEffect] = [], risk: String) {
        self.effects = effects
        self.risk = risk
    }

    /// "Can change your calendar. Leaves this device." or nothing.
    public var label: String { effects.map { $0.label + "." }.joined(separator: " ") }
}

extension ChoiceNote {
    /// Under an access level for calendars or reminders.
    /// - Parameter brains: every brain some feature uses (`Vault.brainsInUse`).
    public static func access(_ access: AccessLevel, reminders: Bool, policy: AccessPolicy, brains: [BrainKind]) -> ChoiceNote {
        // What a brain off the device would be sent doesn't depend on whether the source may be
        // changed, so it is asked as if this level were chosen.
        let source: ConnectorID = reminders ? .reminders : .calendar
        var chosen = policy
        var grant = policy.grant(for: source)
        grant.access = access
        chosen.set(grant, for: source)
        let leaves: [ChoiceEffect] = access > .off
            && !PrivacyLines.cloudBrainsSeeing(source, policy: chosen, brains: brains).isEmpty ? [.leavesDevice] : []
        switch access {
        case .off:
            return ChoiceNote(risk: reminders ? "To do stays empty." : "Today and the Board show no events.")
        case .read:
            return ChoiceNote(effects: [.onlyLooks] + leaves,
                              risk: "Anyone who can unlock Inglenook sees your \(reminders ? "reminders" : "week").")
        default:
            return ChoiceNote(effects: [reminders ? .changesReminders : .changesCalendar] + leaves,
                              risk: "On a shared \(reminders ? "list" : "calendar"), a mistake reaches everyone who shares it.")
        }
    }

    /// Under a briefing level.
    public static func briefing(_ level: BriefingLevel) -> ChoiceNote {
        switch level {
        case .off: ChoiceNote(risk: "The widget and the morning notification have nothing to tell you.")
        case .summary: ChoiceNote(risk: "Anyone near your phone can see the numbers, and nothing else about them.")
        case .details: ChoiceNote(risk: "Anyone near your phone can read them, your children's names included.")
        }
    }

    /// Under a lock delay. A phone that locks takes Inglenook with it, whatever the delay.
    public static func lock(_ delay: LockDelay) -> ChoiceNote {
        switch delay {
        case .atOnce: ChoiceNote(risk: "You unlock it each time you come back.")
        case .oneMinute, .fiveMinutes:
            ChoiceNote(risk: "Until then, anyone holding your unlocked phone can open it.")
        }
    }
}

extension BrainKind {
    /// What this brain gives, in a line.
    public var benefitLine: String {
        switch self {
        case .onDevice: "Answers about your family's days, on this device, with no key and no bill."
        case .privateCloud: "Longer answers than the brain on this device, with no key and no bill."
        case .claude, .openAI, .gemini: "Better at planning, and at long or awkward questions."
        case .ollama: "A brain on a computer of your own, so no AI company is sent your questions."
        }
    }

    /// Where a question goes and what that risks.
    public var note: ChoiceNote {
        switch self {
        case .onDevice:
            ChoiceNote(risk: "Nothing you ask is sent anywhere. It can be wrong or miss something, so check what matters.")
        case .privateCloud:
            ChoiceNote(effects: [.leavesDevice],
                       risk: "What you ask goes to Apple's Private Cloud Compute, with whatever each source allows.")
        case .claude, .openAI, .gemini:
            ChoiceNote(effects: [.leavesDevice],
                       risk: "What you ask goes to \(name), with whatever each source allows. They hold it under their own terms, and you pay for what you use.")
        case .ollama:
            ChoiceNote(effects: [.leavesDevice],
                       risk: "What you ask goes to the address you type, with whatever each source allows. Use one you trust.")
        }
    }
}

/// What was chosen, sorted by what it can do, for the walk-through's last screen.
public enum ChosenEffects {
    public struct Row: Sendable, Equatable, Identifiable {
        public var effect: ChoiceEffect
        /// What has this effect: "Calendars, Reminders".
        public var value: String
        public var id: String { effect.rawValue }
    }

    /// One row for each effect, in the same order each time, with "Nothing" where none has it.
    public static func rows(in vault: Vault) -> [Row] {
        let policy = vault.policy
        let brains = vault.brainsInUse.map(\.kind)
        let calendar = policy.grant(for: .calendar).access
        let reminders = policy.grant(for: .reminders).access
        var looks: [String] = []
        if calendar == .read { looks.append(SetupStep.calendars.title) }
        if reminders == .read { looks.append(SetupStep.reminders.title) }
        var changes: [Row] = []
        if calendar > .read { changes.append(Row(effect: .changesCalendar, value: "When you say so")) }
        if reminders > .read { changes.append(Row(effect: .changesReminders, value: "When you say so")) }
        // "When you say so" holds only while every change waits. One set to run by itself says that.
        for index in changes.indices {
            let source: ConnectorID = changes[index].effect == .changesCalendar ? .calendar : .reminders
            if PrivacyLines.someChangesRunWithoutAsking(on: source, grant: policy.grant(for: source), brains: brains) {
                changes[index].value = "Some without asking"
            }
        }
        var seen: [BrainKind] = []
        for brain in brains where brain.leavesDevice && !seen.contains(brain) { seen.append(brain) }
        let leaves = seen.map { "What you ask \($0.name)" }
        return [Row(effect: .onlyLooks, value: looks.isEmpty ? "Nothing" : looks.joined(separator: ", "))]
            + changes
            + [Row(effect: .leavesDevice, value: leaves.isEmpty ? "Nothing you ask" : leaves.joined(separator: ", "))]
    }
}
