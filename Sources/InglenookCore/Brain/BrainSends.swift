import Foundation

/// The line in Settings under Brain that says what the brain sends, and where. It is about the
/// brain only: a source that is switched on has its own channel, named on its own screen (rule 1).
/// The words follow the brains in use, so the line is true whichever one is chosen.
public enum BrainSends {
    /// Where one brain sends, or why it can't yet.
    public enum Reach: Equatable, Sendable {
        /// Apple's model on this device: nothing leaves.
        case staysOnDevice
        /// A brain off the device that can be reached now, and where what it is given goes.
        case sends(to: String)
        /// A brain on the user's own account with no key saved: nothing can go to it.
        case noKey
        /// Ollama with no address typed: nothing can go to it.
        case noAddress
    }

    /// Where `brain` sends. `hasKey` says whether a key is saved for a brain that takes one.
    public static func reach(of brain: BrainSettings, hasKey: Bool) -> Reach {
        switch brain.kind {
        case .onDevice:
            return .staysOnDevice
        case .privateCloud:
            // Apple's framework makes the connection, so there is no host to name (rule 1).
            return .sends(to: BrainKind.privateCloudDestination)
        case .claude, .openAI, .gemini:
            return hasKey ? .sends(to: brain.hosts.joined(separator: ", ")) : .noKey
        case .ollama:
            guard let host = brain.hosts.first else { return .noAddress }
            return .sends(to: "\(host) on your network")
        }
    }

    /// Where a brain's words go, said without a host, for a footer: "Anthropic's servers".
    public static func inWords(_ kind: BrainKind) -> String {
        switch kind {
        case .onDevice: "nowhere, since it runs on this device"
        case .privateCloud: BrainKind.privateCloudDestination
        case .claude: "Anthropic's servers"
        case .openAI: "OpenAI's servers"
        case .gemini: "Google's servers"
        case .ollama: "your Ollama computer on your network"
        }
    }

    /// The line for Settings. `brains` is every brain some feature uses, Standard first
    /// (`Vault.brainsInUse`), and `hasKey` says whether a key is saved for a kind that takes one.
    public static func line(for brains: [BrainSettings], hasKey: (BrainKind) -> Bool) -> String {
        var sending: [(name: String, place: String)] = []
        var waiting: [String] = []
        for brain in brains {
            switch reach(of: brain, hasKey: hasKey(brain.kind)) {
            case .staysOnDevice:
                break
            case .sends:
                if !sending.contains(where: { $0.name == brain.kind.name }) { sending.append((brain.kind.name, inWords(brain.kind))) }
            case .noKey:
                let line = "\(brain.kind.name) has no key yet, so nothing is sent to it."
                if !waiting.contains(line) { waiting.append(line) }
            case .noAddress:
                let line = "\(brain.kind.name) has no address yet, so nothing is sent to it."
                if !waiting.contains(line) { waiting.append(line) }
            }
        }

        var sentences: [String] = []
        if sending.isEmpty {
            sentences.append(waiting.isEmpty ? "The AI runs on this device and sends nothing."
                                             : "The AI sends nothing.")
        } else {
            // The place in words: the host itself is a row, never in a footer, where iOS may
            // hyphenate it into a different address (Michael's answer 97, 27 Dec 2026).
            for brain in sending {
                sentences.append("\(brain.name) is sent what you ask and only what you share with it in Settings, Connections. It goes to \(brain.place).")
            }
            sentences.append("Every send is listed in the Sent log.")
        }
        sentences.append(contentsOf: waiting)
        return sentences.joined(separator: " ")
    }

    /// The line for Settings, Privacy, which says whether Inglenook may contact any server too.
    /// - Parameter noServers: nothing that is on may reach one.
    public static func privacyLine(for brains: [BrainSettings], noServers: Bool, hasKey: (BrainKind) -> Bool) -> String {
        let said = Self.line(for: brains, hasKey: hasKey)
        guard noServers else { return said }
        let reaches = brains.map { reach(of: $0, hasKey: hasKey($0.kind)) }
        if reaches.allSatisfy({ $0 == .staysOnDevice }) {
            return "The AI runs on this device, and Inglenook may not contact any server right now."
        }
        // Private Cloud Compute is reached by the system and not by Inglenook, so where it goes is said already.
        let sends = reaches.contains { if case .sends = $0 { true } else { false } }
        return sends ? said : said + " Inglenook may not contact any server right now."
    }
}
