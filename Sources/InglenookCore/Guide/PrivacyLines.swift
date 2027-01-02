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
        seeing.map { "\($0.brain.noun) may see \(manifest.label(for: $0.sees).lowercased()) when you ask it something." }
            .joined(separator: " ")
    }

    /// What a brain off this device that is in use would be sent of a source once it is on. Nil when none would.
    static func brainsWouldSee(_ connector: ConnectorID, policy: AccessPolicy, brains: [BrainKind]) -> String? {
        var chosen = policy
        var grant = policy.grant(for: connector)
        grant.access = max(grant.access, .read)
        chosen.set(grant, for: connector)
        let seeing = cloudBrainsSeeing(connector, policy: chosen, brains: brains)
        return seeing.isEmpty ? nil : maySee(seeing, manifest: ConnectorManifest.manifest(for: connector))
    }

    // MARK: Reading a source (the list of ticks, and a tab whose source was never asked about)

    /// Said where nothing is known of the state. True in every state, because it is conditional.
    public static let readLineWhateverTheState =
        "They are read on this device, where they already are. Nothing is copied, and none of it goes to a cloud AI unless you allow it in Settings, Connections."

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
            return "\(start) No AI you use now is sent them. A cloud AI you choose later may see \(manifest.label(for: allowed).lowercased()), as you chose in Settings, Connections."
        }
        return readLineWhateverTheState
    }

    // MARK: Read and write (a tab whose source was never asked about)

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
            return "Also adds and changes \(things). What you ask for is done and said back, with Undo, unless you chose to be asked first. Of what AI suggests by itself, what you set to Allow and tell me is made without asking, then shown with Undo. The rest waits for your tap."
        }
        return "Also adds and changes \(things). What you ask for is done and said back, with Undo, unless you chose to be asked first. What AI suggests by itself waits for your tap."
    }

    /// The same where nothing is known of the grant. True in every state, because it is conditional.
    public static func readAndWriteLineWhateverTheState(things: String) -> String {
        "Also adds and changes \(things). What you ask for is done and said back, with Undo, unless you chose to be asked first. What AI suggests by itself waits for your tap, unless you choose otherwise in Settings."
    }

    // MARK: A source's detail screen

    /// "Sends to" on a source's detail screen: where the source itself sends, then what the brains
    /// in use may be sent of it, since the row sits under "A cloud brain may see".
    public static func sendsTo(_ manifest: ConnectorManifest, policy: AccessPolicy, brains: [BrainKind]) -> String {
        let itself: String? = if let through = manifest.leavesDeviceThrough {
            "Only what you send yourself, through \(through)"
        } else if manifest.id == .watch {
            "Your own Apple Watch, straight from this phone"
        } else if manifest.id == .companyLogos {
            // Too many for a line. Its own screen names them all.
            CompanyLogos.sentTo(asking: manifest.hosts.count)
        } else if !manifest.hosts.isEmpty {
            manifest.hosts.joined(separator: ", ")
        } else if manifest.userSuppliedHost {
            "Your own network only"
        } else if let apple = appleGets(manifest.id) {
            apple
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
            brainsGet = "No AI you use now is sent it. A cloud AI you choose later may see what you allow under A cloud AI may see."
        } else {
            return itself.map { "\($0). No cloud AI sees it." } ?? "Nothing. It stays on this device, and no cloud AI sees it."
        }
        return "\(itself ?? "Nothing by itself"). \(brainsGet)"
    }

    /// The sources that reach out through Apple's own frameworks. They have no host of ours to name, so what goes and to
    /// whom is said here, as the README's table has it.
    static func appleGets(_ id: ConnectorID) -> String? {
        let maps = ConnectorManifest.appleMapsDestination, weather = ConnectorManifest.appleWeatherDestination
        return switch id {
        case .travel: "\(maps), which gets the start and end of each journey, and an address you save as home"
        case .weather: "\(weather), which gets your area to about a kilometre, and any other place you ask about. \(maps) finds a town you type or name"
        case .daysOut: "\(maps), which gets your area to about a kilometre, the places, and the day and time you'd arrive. With Weather on, \(weather) gets the places too"
        default: nil
        }
    }

    // MARK: Inglenook may (a source's access picker)

    /// Sources Inglenook keeps itself, in the vault. Off on one of these only hides it from every
    /// brain and stops a brain adding to it: the family still sees and uses it in Inglenook.
    public static let offOnlyHidesFromBrains: [ConnectorID] = [.memory, .meals, .profiles, .checkIns, .myBooks, .conversations]

    /// Under "Inglenook may" on a source's screen: what Off does there. True whatever is chosen,
    /// because it says what Off means rather than what is set.
    public static func accessFooter(for manifest: ConnectorManifest) -> String {
        if !manifest.isSwitchable { return "This source is planned for a later version." }
        if manifest.actsOnly {
            return "On lets the AI propose this. Each one waits for your Confirm, and nothing goes until you tap Send."
        }
        switch manifest.id {
        case .memory:
            return "Off hides your facts from every AI, Apple's on-device AI too. Inglenook still keeps them, in What Inglenook knows."
        case .meals:
            return "Off hides your meals and recipes from every AI, Apple's on-device AI too. The plan, recipes and shopping list still work, and are still kept."
        case .profiles:
            return "Off hides the profiles from every AI, Apple's on-device AI too. Inglenook still keeps them, in Settings, People and invites."
        case .checkIns:
            return "Off hides your check-ins from every AI, Apple's on-device AI too. Your check-ins still ask, and their history is still kept."
        case .myBooks:
            return "Off hides your books from every AI, Apple's on-device AI too. My books still works, and is still kept."
        case .conversations:
            return "Off hides past conversations from every AI, Apple's on-device AI too. You can still open and search them, and they are still kept for as long as you chose."
        default:
            return "Off means Inglenook doesn't read it at all."
        }
    }

    // MARK: A cloud brain may see (a source's picker)

    /// Every brain off the device that a source's cloud setting covers, by name.
    static let everyBrainOffTheDevice =
        "Claude, ChatGPT, Gemini, Private Cloud Compute, Ollama, the Claude app and AI apps on the Mac"

    /// Under "A cloud brain may see", and behind "Which brains this covers".
    public static func cloudPicker(for manifest: ConnectorManifest,
                                   visibility: CloudVisibility) -> (footer: String, paragraphs: [String]) {
        let onDevice = "Apple's on-device AI sees what Inglenook can read, because it never leaves the device."
        guard manifest.onlyForYourKey(visibility) else {
            return ("Applies to every AI that leaves the device.",
                    ["Applies to every AI that leaves the device: \(everyBrainOffTheDevice).", onDevice])
        }
        let chosen = manifest.label(for: visibility)
        return ("\(chosen) goes only to Claude, ChatGPT or Gemini on your own key.",
                ["\(chosen) goes only to Claude, ChatGPT or Gemini on your own key, because you chose that account.",
                 "Private Cloud Compute, Ollama, the Claude app and AI apps on the Mac still get \(manifest.label(for: manifest.maxCloudVisibility).lowercased()).",
                 onDevice])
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
    /// proposals wait too, so they are named with the kind they sit beside. A person built by AI
    /// waits as well (Michael's default for question 72, 27 Dec 2026). A change to an event or a reminder the person
    /// asked for themselves is done, with Undo, or has their yes in place of the tap (`WhenIAsk`, `SpokenYes`).
    public static let whatAlwaysWaits = [
        "Whatever you choose, four kinds of change always wait for your tap.",
        "Anything that deletes. A change that writes over what is there waits too, unless you asked for it in your own words.",
        "Anything that leaves this device, such as a message, an email, an invite or a Shortcut.",
        "Anything built from words someone else wrote, such as an email, a capture, a pasted answer or a shared list, and anything a skill or an AI app on the Mac proposes.",
        "Anything that changes what Inglenook does later by itself, such as a new skill or when a check-in asks.",
        "A person AI drafts for People waits too, since a wrong allergy matters, and so do a visit AI puts down and a family aim it suggests."
    ]

    /// All of it, as one text.
    public static var alwaysWaits: String { whatAlwaysWaits.joined(separator: " ") }

    /// The same for controlling the home, said on its own screen only (Michael's decision, 30 Dec 2026).
    public static let homeAlwaysWaits =
        "Locks, garage doors and the alarm always need your tap and Face ID, every time and both ways, whoever asked. "
        + "An automation always waits for your tap. Anything an AI off this device suggests by itself waits too."
}
