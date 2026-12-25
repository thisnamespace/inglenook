import Foundation

/// The lines that tell a person what Inglenook does with their data, chosen from the real state:
/// the grant, the brains in use, and what each of those brains may see. A line here must be true
/// in every state, so each takes the state and none is fixed text where the state can change it.
/// What a brain may see is always asked of `AccessPolicy.cloudVisibility(for:yourKey:)`, never a
/// grant's raw value (rule 8).
public enum PrivacyLines {
    /// Each brain in use that leaves the device and may see something of this source, with how much.
    static func cloudBrainsSeeing(_ connector: ConnectorID, policy: AccessPolicy,
                                  brains: [BrainKind]) -> [(brain: BrainKind, sees: CloudVisibility)] {
        var seen: [BrainKind] = []
        var result: [(brain: BrainKind, sees: CloudVisibility)] = []
        for brain in brains where brain.leavesDevice && !seen.contains(brain) {
            seen.append(brain)
            let visibility = policy.cloudVisibility(for: connector, yourKey: brain.usesYourKey)
            if visibility > .none { result.append((brain, visibility)) }
        }
        return result
    }

    /// "Claude (Anthropic) may see titles and times", one sentence for each brain that sees something.
    private static func maySee(_ seeing: [(brain: BrainKind, sees: CloudVisibility)],
                               manifest: ConnectorManifest) -> String {
        seeing.map { "\($0.brain.name) may see \(manifest.label(for: $0.sees).lowercased()) when you ask it something." }
            .joined(separator: " ")
    }

    // MARK: Reading a source (the walk-through, and a tab whose source was never asked about)

    /// Said where nothing is known of the state. True in every state, because it is conditional.
    public static let readLineWhateverTheState =
        "They are read on this device, where they already are. Nothing is copied, and none of it goes to a cloud brain unless you allow it in Settings, Connections."

    /// Where a source is read, and whether any of it goes to a brain off the device.
    /// - Parameter brains: every brain some feature uses (`Vault.brainsInUse`).
    public static func readLine(for connector: ConnectorID, policy: AccessPolicy, brains: [BrainKind]) -> String {
        let manifest = ConnectorManifest.manifest(for: connector)
        let seeing = cloudBrainsSeeing(connector, policy: policy, brains: brains)
        let start = "They are read on this device, where they already are. Nothing is copied."
        if !seeing.isEmpty {
            return "\(start) \(maySee(seeing, manifest: manifest)) You chose that in Settings, Connections."
        }
        // The most any brain off the device could get: one on the user's own key.
        let allowed = policy.cloudVisibility(for: connector, yourKey: true)
        if allowed > .none {
            return "\(start) No brain you use now is sent them. A cloud brain you choose later may see \(manifest.label(for: allowed).lowercased()), as you chose in Settings, Connections."
        }
        return readLineWhateverTheState
    }

    // MARK: Read and write (the walk-through, and a tab whose source was never asked about)

    /// True when some change to this source would run without a tap, for a brain in use: the user
    /// chose Allow and tell me for it, and the brain is Apple's on this device or they let cloud
    /// brains act too. The same test `ActionValidator` makes (rule 4).
    public static func someChangesRunWithoutAsking(on connector: ConnectorID, grant: Grant, brains: [BrainKind]) -> Bool {
        let chosen = ToolDescriptor.all.contains {
            $0.connector == connector && $0.mayRunWithoutAsking && !$0.learns && grant.approval(for: $0.id) == .allowAndTell
        }
        return chosen && brains.contains { $0 == .onDevice || grant.cloudMayAct }
    }

    /// What Read and write adds, for a source whose changes may or may not wait for a tap.
    public static func readAndWriteLine(things: String, on connector: ConnectorID, grant: Grant, brains: [BrainKind]) -> String {
        if someChangesRunWithoutAsking(on: connector, grant: grant, brains: brains) {
            return "Also adds and changes \(things). Changes you set to Allow and tell me are made without asking, then shown with Undo. The rest wait for your tap."
        }
        return "Also adds and changes \(things). Each change waits for your tap."
    }

    /// The same where nothing is known of the grant. True in every state, because it is conditional.
    public static func readAndWriteLineWhateverTheState(things: String) -> String {
        "Also adds and changes \(things). Each change waits for your tap unless you choose otherwise in Settings."
    }

    // MARK: A source's detail screen

    /// "Sends to" on a source's detail screen: where the source itself sends, then what the brains
    /// in use may be sent of it, since the row sits under "A cloud brain may see".
    public static func sendsTo(_ manifest: ConnectorManifest, policy: AccessPolicy, brains: [BrainKind]) -> String {
        let itself: String? = if let through = manifest.leavesDeviceThrough {
            "Only what you send yourself, through \(through)"
        } else if !manifest.hosts.isEmpty {
            manifest.hosts.joined(separator: ", ")
        } else if manifest.userSuppliedHost {
            "Your own network only"
        } else {
            nil
        }
        // A source that only acts reads nothing, and some sources show a brain nothing at all.
        guard !manifest.actsOnly, manifest.ownKeyMaxCloudVisibility > .none else {
            return itself ?? "Nothing. It stays on this device"
        }
        let seeing = cloudBrainsSeeing(manifest.id, policy: policy, brains: brains)
        let brainsGet: String
        if !seeing.isEmpty {
            brainsGet = maySee(seeing, manifest: manifest)
        } else if policy.cloudVisibility(for: manifest.id, yourKey: true) > .none {
            brainsGet = "No brain you use now is sent it. A cloud brain you choose later may see what you allow under A cloud brain may see."
        } else {
            return itself.map { "\($0). No cloud brain sees it." } ?? "Nothing. It stays on this device, and no cloud brain sees it."
        }
        return "\(itself ?? "Nothing by itself"). \(brainsGet)"
    }

    // MARK: Outside the lock

    /// What the briefing level Off leaves showing while Inglenook is locked (rule 10, and the
    /// README's "What shows outside the lock"): a check-in's notification, worded with no question,
    /// title or name, whose Done is the one thing written from the lock screen; and a timer's
    /// countdown, labelled only "Timer".
    public static let briefingOff =
        "No titles, names or counts show outside Inglenook. A check-in's notification says only that one is waiting, and its Done works without unlocking. A timer shows only its countdown."

    // MARK: What always waits

    /// Rule 4's four kinds, in plain words. `ActionValidator` decides; this only says what it does.
    /// Changing an event or reminder writes over what was there, and a skill's or a Mac app's
    /// proposals wait too, so they are named with the kind they sit beside.
    public static let alwaysWaits =
        "Whatever you choose, four kinds of change always wait for your tap. "
        + "Anything that deletes, or writes over what is there. "
        + "Anything that leaves this device, such as a message, an email, an invite or a Shortcut. "
        + "Anything built from words someone else wrote, such as an email, a capture, a pasted answer or a shared list, and anything a skill or an AI app on the Mac proposes. "
        + "Anything that changes what Inglenook does later by itself, such as a new skill or when a check-in asks."
}
