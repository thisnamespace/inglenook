import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum BrainKind: String, Codable, Sendable, CaseIterable {
    case onDevice
    /// Apple's larger model on Private Cloud Compute (iOS 27). Apple's framework makes the
    /// connection, so Inglenook opens none and declares no host, but it counts as leaving the device.
    case privateCloud
    case claude
    case openAI
    case gemini
    case ollama

    public var name: String {
        switch self {
        case .onDevice: "Apple's on-device AI"
        case .privateCloud: "Apple Private Cloud Compute"
        case .claude: "Claude (Anthropic)"
        case .openAI: "ChatGPT (OpenAI)"
        case .gemini: "Gemini (Google)"
        case .ollama: "Ollama on your network"
        }
    }

    /// The brain as a noun in a sentence: "Answered by Apple's on-device brain". `name` is the
    /// form for a row in a list of brains; the on-device brain has the same words in both.
    public var noun: String {
        switch self {
        case .onDevice: "Apple's on-device AI"
        case .privateCloud: "Apple's larger AI on Private Cloud Compute"
        default: name
        }
    }

    /// What Inglenook wrote for Apple's on-device brain before it had one noun. A brain's name is
    /// kept with a learned fact, a skill, a trial and a change made without asking, so these are
    /// still read.
    static let earlierOnDeviceWords = ["On this device (Apple)", "Apple's model on this device", "Apple's on-device model", "Apple's on-device brain"]

    /// A brain's name as it was kept, put as a noun for a sentence. Anything that isn't a brain's
    /// name, such as "Claude" for a pasted answer, comes back as it was.
    public static func inSentence(_ kept: String) -> String {
        if earlierOnDeviceWords.contains(kept) { return BrainKind.onDevice.noun }
        return allCases.first { $0.name == kept }?.noun ?? kept
    }

    /// True for every brain except Apple's on-device model.
    public var leavesDevice: Bool { self != .onDevice }

    /// True for Apple's two models, which the app reaches through Apple's framework, not HTTP.
    /// They take one prompt per question, so earlier turns are written into it.
    public var runsOnAppleModels: Bool { self == .onDevice || self == .privateCloud }

    /// What the Sent log names as the destination when the brain has no host of its own.
    public static let privateCloudDestination = "Apple Private Cloud Compute"

    /// True for a brain on the user's own account: Claude, ChatGPT or Gemini with their key.
    /// These may see a source up to `ownKeyMaxCloudVisibility`, because the user chose that account.
    public var usesYourKey: Bool { needsAPIKey }

    public var needsAPIKey: Bool {
        switch self {
        case .claude, .openAI, .gemini: true
        case .onDevice, .privateCloud, .ollama: false
        }
    }

    /// A starting model the user can change in Settings. Checked against each provider's docs on
    /// 30 Dec 2026. A brain already chosen keeps the model it was given, since that is kept with it.
    public var defaultModel: String {
        switch self {
        case .onDevice, .privateCloud: "system"
        case .claude: "claude-sonnet-5-6"
        case .openAI: "gpt-6.2-sol"
        case .gemini: "gemini-flash-latest"
        case .ollama: "llama3.3"
        }
    }
}

public struct BrainSettings: Codable, Sendable, Hashable {
    public var kind: BrainKind
    public var model: String
    /// Only for Ollama, for example "192.168.1.20:11434".
    public var ollamaHost: String

    public init(kind: BrainKind = .onDevice, model: String? = nil, ollamaHost: String = "") {
        self.kind = kind
        self.model = model ?? kind.defaultModel
        self.ollamaHost = ollamaHost
    }

    public static let onDevice = BrainSettings()

    /// The hosts this brain may reach. Empty for Apple's two models: iOS makes the Private Cloud
    /// Compute connection itself, as it does for iCloud, so the network guard allows nothing new.
    public var hosts: [String] {
        switch kind {
        case .onDevice, .privateCloud: []
        case .claude: ["api.anthropic.com"]
        case .openAI: ["api.openai.com"]
        case .gemini: ["generativelanguage.googleapis.com"]
        case .ollama: HostName.host(of: ollamaHost).map { [$0] } ?? []
        }
    }
}

public enum BrainError: Error, Equatable, Sendable {
    case missingAPIKey
    case badHost
    case onDeviceHasNoRequest
    case privateCloudHasNoRequest
    case unreadableResponse(String)
    case provider(status: Int, message: String)
    /// The AI read it and chose not to answer. Not a fault, and asking the same again won't help.
    case declined
}

/// Builds the HTTP request for a cloud brain. Pure, so tests can check exactly what would be sent.
public enum BrainRequest {
    /// - Parameter history: earlier turns of the conversation, oldest first. Only the latest
    ///   question carries the context block, read fresh.
    /// - Parameter streaming: asks for the answer as it is written, read by `BrainStream`. The same
    ///   words go to the same host either way.
    public static func make(settings: BrainSettings, apiKey: String?, system: String, user: String,
                            history: [ConversationTurn] = [], streaming: Bool = false) throws -> URLRequest {
        let earlier: [[String: String]] = history.map { ["role": $0.role.rawValue, "content": $0.promptText] }
        let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if settings.kind.needsAPIKey && key.isEmpty { throw BrainError.missingAPIKey }

        var request: URLRequest
        var body: [String: Any]

        switch settings.kind {
        case .onDevice:
            throw BrainError.onDeviceHasNoRequest

        case .privateCloud:
            throw BrainError.privateCloudHasNoRequest

        case .claude:
            request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            body = [
                "model": settings.model,
                "max_tokens": claudeMaxTokens,
                "system": system,
                "messages": earlier + [["role": "user", "content": user]]
            ]

        case .openAI:
            request = URLRequest(url: URL(string: "https://api.openai.com/v1/chat/completions")!)
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            body = [
                "model": settings.model,
                "store": false,
                "messages": [["role": "system", "content": system]] + earlier + [["role": "user", "content": user]]
            ]

        case .gemini:
            let model = settings.model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? settings.model
            request = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):\(streaming ? "streamGenerateContent?alt=sse" : "generateContent")")!)
            request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
            body = [
                // Google stores generateContent requests by default on new paid projects; this opts out.
                "store": false,
                "systemInstruction": ["parts": [["text": system]]],
                // Gemini calls Inglenook's side "model".
                "contents": history.map { ["role": $0.role == .user ? "user" : "model", "parts": [["text": $0.promptText]]] }
                    + [["role": "user", "parts": [["text": user]]]]
            ]

        case .ollama:
            guard let host = HostName.host(of: settings.ollamaHost),
                  let url = URL(string: "\(HostName.scheme(of: settings.ollamaHost))://\(HostName.hostAndPort(of: settings.ollamaHost) ?? host)/api/chat") else {
                throw BrainError.badHost
            }
            request = URLRequest(url: url)
            body = [
                "model": settings.model,
                "stream": false,
                "messages": [["role": "system", "content": system]] + earlier + [["role": "user", "content": user]]
            ]
        }

        // Gemini is asked by its address instead, above.
        if streaming, settings.kind != .gemini { body["stream"] = true }
        // ChatGPT says what a streamed answer used only when it is asked to, in one last line.
        if streaming, settings.kind == .openAI { body["stream_options"] = ["include_usage": true] }
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        // How long to wait with nothing coming. An answer that isn't streamed says nothing until it is whole, and the newer
        // models think first.
        request.timeoutInterval = streaming ? 90 : 180
        return request
    }

    /// The most Claude may write in one answer. 2,048 cut long answers off part-way, losing the
    /// changes at the end of them. The newer models' thinking counts towards it too and can't be switched off, so this leaves
    /// room for both, and a cut-off answer still says so (`wasCutOff`). Only what is written is paid for.
    public static let claudeMaxTokens = 16_000

    /// True when the provider stopped the answer because it ran out of room, not because it had
    /// finished: Claude's `max_tokens`, ChatGPT's and Ollama's `length`, Gemini's `MAX_TOKENS`.
    /// Such an answer may be half a sentence, with the changes it was about to propose lost.
    public static func wasCutOff(_ data: Data, kind: BrainKind) -> Bool {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        switch kind {
        case .onDevice, .privateCloud:
            return false
        case .claude:
            return json["stop_reason"] as? String == "max_tokens"
        case .openAI:
            let choices = json["choices"] as? [[String: Any]]
            return choices?.first?["finish_reason"] as? String == "length"
        case .gemini:
            let candidates = json["candidates"] as? [[String: Any]]
            return candidates?.first?["finishReason"] as? String == "MAX_TOKENS"
        case .ollama:
            return json["done_reason"] as? String == "length"
        }
    }

    public static func wasDeclined(_ data: Data, kind: BrainKind) -> Bool {
        (try? JSONSerialization.jsonObject(with: data) as? [String: Any]).map { declined($0, kind: kind) } ?? false
    }

    /// True when the company's AI said no: an answer with no words in it, or only the start of some, which used to be
    /// called unreadable.
    static func declined(_ json: [String: Any], kind: BrainKind) -> Bool {
        switch kind {
        case .onDevice, .privateCloud, .ollama:
            return false
        case .claude:
            return json["stop_reason"] as? String == "refusal"
        case .openAI:
            let choice = (json["choices"] as? [[String: Any]])?.first
            let refusal = (choice?["message"] as? [String: Any])?["refusal"] as? String
            if choice?["finish_reason"] as? String == "content_filter" || refusal?.isEmpty == false { return true }
            // The other way ChatGPT answers, for a web search: a message that is only a refusal.
            let parts = (json["output"] as? [[String: Any]] ?? []).flatMap { $0["content"] as? [[String: Any]] ?? [] }
            return parts.contains { $0["type"] as? String == "refusal" } && !parts.contains { $0["type"] as? String == "output_text" }
        case .gemini:
            if (json["promptFeedback"] as? [String: Any])?["blockReason"] != nil { return true }
            let reason = (json["candidates"] as? [[String: Any]])?.first?["finishReason"] as? String
            return ["SAFETY", "RECITATION", "BLOCKLIST", "PROHIBITED_CONTENT", "SPII"].contains(reason ?? "")
        }
    }

    /// Pulls the reply text out of each provider's response.
    public static func text(from data: Data, kind: BrainKind) throws -> String {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw BrainError.unreadableResponse("not JSON")
        }
        if declined(json, kind: kind) { throw BrainError.declined }
        let text: String?
        switch kind {
        case .onDevice, .privateCloud:
            text = nil
        case .claude:
            let blocks = json["content"] as? [[String: Any]]
            text = blocks?.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined()
        case .openAI:
            let choices = json["choices"] as? [[String: Any]]
            let message = choices?.first?["message"] as? [String: Any]
            text = message?["content"] as? String
        case .gemini:
            let candidates = json["candidates"] as? [[String: Any]]
            let content = candidates?.first?["content"] as? [String: Any]
            let parts = content?["parts"] as? [[String: Any]]
            text = parts?.compactMap { $0["text"] as? String }.joined()
        case .ollama:
            let message = json["message"] as? [String: Any]
            text = message?["content"] as? String
        }
        guard let text, !text.isEmpty else { throw BrainError.unreadableResponse("no text in reply") }
        return text
    }
}

/// Small helpers for user-typed hosts such as "192.168.1.20:11434" or "http://homeassistant.local:8123".
public enum HostName {
    /// "https" when the user typed it, and for a Tailscale name, which iOS allows over https only.
    /// Otherwise "http", which iOS allows on the network the device is in.
    public static func scheme(of input: String) -> String {
        let typed = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if typed.hasPrefix("https://") { return "https" }
        return !typed.contains("://") && place(of: typed) == .tailnetName ? "https" : "http"
    }

    public static func hostAndPort(of input: String) -> String? {
        var value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return nil }
        if !value.contains("://") { value = "http://" + value }
        guard let components = URLComponents(string: value), let host = components.host, !host.isEmpty else { return nil }
        if let port = components.port { return "\(host):\(port)" }
        return host
    }

    public static func host(of input: String) -> String? {
        var value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return nil }
        if !value.contains("://") { value = "http://" + value }
        guard let host = URLComponents(string: value)?.host, !host.isEmpty else { return nil }
        return host.lowercased()
    }
}
