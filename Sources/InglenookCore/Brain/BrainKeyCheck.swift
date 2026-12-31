import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Checks a key, or an Ollama address, by asking the provider which models it offers. The request
/// carries the key and nothing else: no question, no source, no name. The answer fills the model
/// list in Settings, so a model's name needn't be typed from memory.
public enum BrainKeyCheck {
    /// Pure, so tests can check exactly what would be sent.
    public static func request(settings: BrainSettings, apiKey: String?) throws -> URLRequest {
        let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if settings.kind.needsAPIKey && key.isEmpty { throw BrainError.missingAPIKey }

        var request: URLRequest
        switch settings.kind {
        case .onDevice:
            throw BrainError.onDeviceHasNoRequest
        case .privateCloud:
            throw BrainError.privateCloudHasNoRequest
        case .claude:
            request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models")!)
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        case .openAI:
            request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        case .gemini:
            request = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models")!)
            request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        case .ollama:
            guard let host = HostName.host(of: settings.ollamaHost),
                  let url = URL(string: "\(HostName.scheme(of: settings.ollamaHost))://\(HostName.hostAndPort(of: settings.ollamaHost) ?? host)/api/tags") else {
                throw BrainError.badHost
            }
            request = URLRequest(url: url)
        }
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        return request
    }

    /// The models in a provider's answer that can hold a conversation, the newest first. Ollama's are by name.
    public static func models(in data: Data, kind: BrainKind) -> [String] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        let names: [String]
        switch kind {
        case .onDevice, .privateCloud:
            names = []
        case .claude:
            names = (json["data"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
        case .openAI:
            names = (json["data"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }.filter { canAnswer($0, kind) }
        case .gemini:
            names = (json["models"] as? [[String: Any]] ?? []).compactMap { model -> String? in
                guard let name = model["name"] as? String,
                      (model["supportedGenerationMethods"] as? [String] ?? []).contains("generateContent") else { return nil }
                let id = name.hasPrefix("models/") ? String(name.dropFirst("models/".count)) : name
                return canAnswer(id, kind) ? id : nil
            }
        case .ollama:
            names = (json["models"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
        }
        let found = Array(Set(names.filter { !$0.isEmpty })).sorted()
        return kind.usesYourKey ? BrainRouting.newestFirst(found) : found
    }

    /// The lists also hold models for speech, pictures, embeddings and the like, which can't answer in Ask, and some of
    /// OpenAI's that are only for an address Ask doesn't use. By name, since neither list says it any other way.
    static func canAnswer(_ id: String, _ kind: BrainKind) -> Bool {
        let name = id.lowercased()
        let other = ["embedding", "whisper", "tts", "dall-e", "image", "audio", "realtime", "moderation", "transcribe", "computer-use", "deep-research"]
        guard !other.contains(where: { name.contains($0) }) else { return false }
        let words = Set(name.split(whereSeparator: { $0 == "-" || $0 == "." || $0 == ":" }).map(String.init))
        switch kind {
        case .openAI:
            return words.isDisjoint(with: ["sora", "babbage", "davinci", "instruct", "codex", "pro"])
        case .gemini:
            return words.isDisjoint(with: ["imagen", "veo", "lyria", "live", "robotics", "aqa", "banana"])
        case .onDevice, .privateCloud, .claude, .ollama:
            return true
        }
    }

    /// What Settings says after a check that worked.
    public static func worked(_ kind: BrainKind, models: Int) -> String {
        let found = models == 1 ? "1 model" : "\(models) models"
        return kind == .ollama ? "Ollama answered: \(found)." : "The key works: \(found) to choose from."
    }

    /// What Settings says after a check that failed, in words that name the likely cause.
    public static func problem(_ error: Error, kind: BrainKind, address: String = "") -> String {
        if let error = error as? BrainError {
            switch error {
            case .missingAPIKey:
                return "Type or save a key first."
            case .badHost:
                return HostName.problem(with: address) ?? "That isn't an address Inglenook can use. Try something like 192.168.1.20:11434."
            case .provider(let status, _) where status == 401 || status == 403:
                return "\(kind.name) refused the key (\(status)). Check it was copied whole, and that it hasn't been deleted or run out of credit."
            case .provider(let status, _):
                return "\(kind.name) answered with an error (\(status)). The key may still be fine: try again later."
            default:
                break
            }
        }
        if let error = error as? NetworkGuardError, case .hostNotAllowed(let host) = error {
            return "Inglenook may not contact \(host) with this AI chosen."
        }
        if kind == .ollama { return "Couldn't reach \(kind.name). \(HostName.problem(with: address) ?? HostName.unreachable(address))" }
        return "Couldn't reach \(kind.name). \(error.localizedDescription)"
    }
}
