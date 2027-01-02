import Foundation
import InglenookCore
#if canImport(FoundationModels)
import FoundationModels
#endif

enum OnDeviceBrain {
    /// Apple's on-device model needs iOS 26 on an iPhone 15 Pro or newer, with Apple Intelligence
    /// switched on. Inglenook runs from iOS 18, so every use is checked at run time.
    static var isAvailable: Bool { status == .ready }

    /// Apple's availability value, mapped onto Inglenook's own so the wording is tested in InglenookCore.
    static var status: OnDeviceStatus {
        #if DEBUG
        // A UI test chose a stand-in: scripted answers, or no model at all.
        if let mode = UITestBrain.mode { return mode == .scripted ? .ready : .deviceNotEligible }
        #endif
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return .ready
            case .unavailable(.deviceNotEligible):
                return .deviceNotEligible
            case .unavailable(.appleIntelligenceNotEnabled):
                return .switchedOff
            case .unavailable(.modelNotReady):
                return .notReady
            default:
                return .unknown
            }
        }
        #endif
        return .deviceNotEligible
    }

    static var unavailableReason: String { status.message }

    #if canImport(FoundationModels)
    /// Held from `prewarm` until an answer has been written, so the model stays loaded. No question is ever put to it.
    /// `Any`, since a stored property can't be marked for newer systems only.
    @MainActor private static var warmed: Any?
    #endif

    /// Loads the model while someone types, so their first answer doesn't wait for it. It is told and asked nothing.
    @MainActor
    static func prewarm() {
        #if DEBUG
        if UITestBrain.mode != nil { return }
        #endif
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *), isAvailable {
            let session = OnDeviceModel.session(instructions: "")
            session.prewarm()
            warmed = session
        }
        #endif
    }

    /// How many events, reminders and facts go into one question. The window differs by phone:
    /// on iOS 27 an iPhone 17 Pro reports about twice the window of an iPhone 16, so ask the model.
    static var contextItemLimit: Int {
        #if canImport(FoundationModels)
        if #available(iOS 26.4, macOS 26.4, *) {
            return OnDeviceBudget.itemLimit(contextSize: SystemLanguageModel.default.contextSize)
        }
        #endif
        return OnDeviceBudget.itemLimit(contextSize: nil)
    }

    static func respond(system: String, user: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            do {
                return try await OnDeviceModel.session(instructions: system).respond(to: user).content
            } catch {
                try Task.checkCancellation()
                let stop = OnDeviceStop(error)
                guard stop == .declined else { throw stop }
                // What it won't write one time it often will the next, since it doesn't write the same words twice.
                do { return try await OnDeviceModel.session(instructions: system).respond(to: user).content } catch {
                    try Task.checkCancellation()
                    throw OnDeviceStop(error)
                }
            }
        }
        #endif
        throw BrainError.unreadableResponse(unavailableReason)
    }

    /// An answer in `BrainReply`'s shape. Apple stops its form for some ordinary questions, and always the same ones, so
    /// one it stops is asked again for plain words, under the same guard, and read as any other AI's answer is.
    /// - Parameter wordsOnly: a question with nothing to propose, so only words are asked for (`GuidedWords`).
    /// - Parameter progress: given the words so far each time there are more, to show as they are written.
    @MainActor
    static func reply(system: String, user: String, wordsOnly: Bool = false, progress: ((String) -> Void)? = nil) async throws -> BrainReply {
        do {
            return try await guidedReply(system: system, user: user, wordsOnly: wordsOnly, progress: progress)
        } catch {
            try Task.checkCancellation()
            guard isAvailable else { throw error }
            let stop = OnDeviceStop(error)
            guard stop == .declined else { throw stop }
            let reply = BrainReply.parse(try await respond(system: system, user: user))
            progress?(reply.reply)
            return wordsOnly ? BrainReply(reply: reply.reply, mentions: reply.mentions) : reply
        }
    }

    /// The same through guided generation, so it can't be malformed.
    @MainActor
    private static func guidedReply(system: String, user: String, wordsOnly: Bool = false, progress: ((String) -> Void)? = nil) async throws -> BrainReply {
        #if DEBUG
        if UITestBrain.mode == .scripted { return UITestBrain.reply(to: user) }
        #endif
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            defer { warmed = nil }
            let session = OnDeviceModel.session(instructions: system)
            if wordsOnly {
                guard let progress else {
                    return try await session.respond(to: user, generating: GuidedWords.self, options: GuidedReply.options).content.brainReply
                }
                var latest: GeneratedContent?
                for try await snapshot in session.streamResponse(to: user, generating: GuidedWords.self, options: GuidedReply.options) {
                    latest = snapshot.rawContent
                    if let words = snapshot.content.reply { progress(words) }
                }
                guard let latest else { throw BrainError.unreadableResponse("no text in reply") }
                return try GuidedWords(latest).brainReply
            }
            if let progress {
                var latest: GeneratedContent?
                for try await snapshot in session.streamResponse(to: user, generating: GuidedReply.self, options: GuidedReply.options) {
                    latest = snapshot.rawContent
                    if let words = snapshot.content.reply { progress(words) }
                }
                guard let latest else { throw BrainError.unreadableResponse("no text in reply") }
                return try GuidedReply(latest).brainReply
            }
            return try await session.respond(to: user, generating: GuidedReply.self, options: GuidedReply.options)
                .content.brainReply
        }
        #endif
        throw BrainError.unreadableResponse(unavailableReason)
    }
}

/// Apple's larger model on Private Cloud Compute (iOS 27). Apple's framework makes the connection,
/// as iOS does for iCloud, so nothing here calls URLSession and the network guard allows no new host.
/// It needs Apple's managed entitlement on the developer account; without it Apple refuses, and the
/// family sees PrivateCloudStatus.unknown.
enum PrivateCloudBrain {
    static var isAvailable: Bool { status == .ready }

    static var status: PrivateCloudStatus {
        #if canImport(FoundationModels)
        if #available(iOS 27.0, macOS 27.0, *) {
            let model = PrivateCloudComputeLanguageModel()
            switch model.availability {
            case .available:
                return model.quotaUsage.isLimitReached ? .dailyLimitReached : .ready
            case .unavailable(let reason):
                switch reason {
                case .deviceNotEligible: return .deviceNotEligible
                case .systemNotReady: return .notReady
                default: return .unknown
                }
            }
        }
        #endif
        return .needsNewerSystem
    }

    static var unavailableReason: String {
        #if canImport(FoundationModels)
        if #available(iOS 27.0, macOS 27.0, *), status == .dailyLimitReached {
            return PrivateCloudStatus.dailyLimitMessage(resetsAt: PrivateCloudComputeLanguageModel().quotaUsage.resetDate, now: Date())
        }
        #endif
        return status.message
    }

    /// How many events, reminders and facts go into one question, from the window Apple reports.
    /// Apple asks the service for the window, so this waits, and falls back to the safe size if it can't tell.
    static func contextItemLimit() async -> Int {
        #if canImport(FoundationModels)
        if #available(iOS 27.0, macOS 27.0, *) {
            let size = try? await PrivateCloudComputeLanguageModel().contextSize
            return OnDeviceBudget.itemLimit(contextSize: size)
        }
        #endif
        return OnDeviceBudget.itemLimit(contextSize: nil)
    }

    static func respond(system: String, user: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 27.0, macOS 27.0, *) {
            return try await withSession(system: system) { session in try await session.respond(to: user).content }
        }
        #endif
        throw BrainError.unreadableResponse(PrivateCloudStatus.needsNewerSystem.message)
    }

    /// An answer in `BrainReply`'s shape through guided generation, so it can't be malformed.
    static func reply(system: String, user: String) async throws -> BrainReply {
        #if canImport(FoundationModels)
        if #available(iOS 27.0, macOS 27.0, *) {
            do {
                return try await withSession(system: system) { session in
                    try await session.respond(to: user, generating: GuidedReply.self, options: GuidedReply.options)
                        .content.brainReply
                }
            } catch {
                try Task.checkCancellation()
                // Apple stops its form for some ordinary questions. Those are asked again for plain words, as on the device.
                guard !(error is BrainError), OnDeviceStop(error) == .declined else { throw error }
                return BrainReply.parse(try await respond(system: system, user: user))
            }
        }
        #endif
        throw BrainError.unreadableResponse(PrivateCloudStatus.needsNewerSystem.message)
    }

    #if canImport(FoundationModels)
    /// Runs one request on Private Cloud Compute, turning Apple's errors into words for the family.
    @available(iOS 27.0, macOS 27.0, *)
    private static func withSession<T>(system: String, _ body: (LanguageModelSession) async throws -> T) async throws -> T {
        let model = PrivateCloudComputeLanguageModel()
        let session = LanguageModelSession(model: model, instructions: system)
        do {
            return try await body(session)
        } catch let error as PrivateCloudComputeLanguageModel.Error {
            let status: PrivateCloudStatus
            switch error {
            case .quotaLimitReached:
                throw BrainError.unreadableResponse(
                    PrivateCloudStatus.dailyLimitMessage(resetsAt: model.quotaUsage.resetDate, now: Date()))
            case .networkFailure: status = .networkFailure
            case .serviceUnavailable: status = .serviceUnavailable
            default: status = .unknown
            }
            throw BrainError.unreadableResponse(status.message)
        }
    }
    #endif
}

/// Refuses every HTTP redirect, so a request only ever reaches the host `NetworkGuard` checked.
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        nil
    }
}

/// Every network request in the app goes through here, and here only.
enum GuardedHTTP {
    struct Result {
        let data: Data
        let host: String
        let bytesSent: Int
    }

    /// - Parameters:
    ///   - limit: the most bytes an answer may have. A longer one is dropped, and the connection stopped. Nil for no limit.
    ///   - seconds: how long it may take from start to finish, however the answer comes. Nil for iOS's own limit.
    static func send(_ request: URLRequest, networkGuard: NetworkGuard, atMost limit: Int? = nil, within seconds: TimeInterval? = nil) async throws -> Result {
        guard let url = request.url, let host = url.host else { throw NetworkGuardError.noHost }
        try networkGuard.check(url)
        // Ephemeral: no cookies, cache or credentials written to disk.
        let session = makeSession(within: seconds)
        defer { session.invalidateAndCancel() }
        // The guard checked this host only, so a redirect is never followed: it would send the
        // body, and a key in a header, to a host nobody switched on. The 3xx reply comes back
        // as it is and is reported below like any other failure.
        let (data, response) = try await answer(to: request, in: session, atMost: limit)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let message = String(data: data.prefix(300), encoding: .utf8) ?? ""
            throw BrainError.provider(status: http.statusCode, message: message)
        }
        return Result(data: data, host: host, bytesSent: request.httpBody?.count ?? 0)
    }

    /// `URLSession.data`, or the same a byte at a time where there is a limit.
    private static func answer(to request: URLRequest, in session: URLSession, atMost limit: Int?) async throws -> (Data, URLResponse) {
        guard let limit else { return try await session.data(for: request, delegate: NoRedirects()) }
        let (bytes, response) = try await session.bytes(for: request, delegate: NoRedirects())
        let failed = (response as? HTTPURLResponse).map { !(200..<300).contains($0.statusCode) } ?? false
        var data = Data()
        for try await byte in bytes {
            // Of an error only the start is read, for its message.
            if failed, data.count == 300 { break }
            guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return (data, response)
    }

    /// `URLRequest.timeoutInterval` starts again with each piece that comes, so the whole of a request has a limit of its own.
    private static func makeSession(within seconds: TimeInterval?) -> URLSession {
        let settings = URLSessionConfiguration.ephemeral
        if let seconds { settings.timeoutIntervalForResource = seconds }
        return URLSession(configuration: settings)
    }

    /// What came back for a picture or the page that names it.
    struct Fetched {
        let data: Data
        /// Where the answer said to go instead. Nothing has gone there: whoever asked decides, and asks again.
        let movedTo: String?
        /// "text/html".
        let kind: String?
        /// More would have come than was asked for.
        let wasCut: Bool
    }

    /// Like `send`, for something public that could be any size: the same guard, and it stops as soon as `limit`
    /// bytes have come. A redirect isn't followed here either, only told of.
    /// - Parameter seconds: how long it may take from start to finish. Two minutes is enough for a large picture on a slow connection.
    static func fetch(_ request: URLRequest, networkGuard: NetworkGuard, atMost limit: Int, within seconds: TimeInterval = 120) async throws -> Fetched {
        guard let url = request.url else { throw NetworkGuardError.noHost }
        try networkGuard.check(url)
        let session = makeSession(within: seconds)
        // Stops the connection too when enough has come.
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request, delegate: NoRedirects())
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if (300..<400).contains(http.statusCode), let place = http.value(forHTTPHeaderField: "Location") {
            return Fetched(data: Data(), movedTo: place, kind: nil, wasCut: false)
        }
        guard (200..<300).contains(http.statusCode) else { throw BrainError.provider(status: http.statusCode, message: "") }
        var data = Data()
        for try await byte in bytes {
            data.append(byte)
            if data.count >= limit { return Fetched(data: data, movedTo: nil, kind: http.mimeType, wasCut: true) }
        }
        return Fetched(data: data, movedTo: nil, kind: http.mimeType, wasCut: false)
    }

    /// Like `send`, for an answer that comes a line at a time. The same guard, the same refusal of
    /// redirects and the same errors; only the reading differs. Returns the host it went to.
    @MainActor
    static func stream(_ request: URLRequest, networkGuard: NetworkGuard, line: (String) throws -> Void) async throws -> String {
        guard let url = request.url, let host = url.host else { throw NetworkGuardError.noHost }
        try networkGuard.check(url)
        let session = URLSession(configuration: .ephemeral)
        // Stops the connection too when the reading stops early, as when Inglenook locks.
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request, delegate: NoRedirects())
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            var body = Data()
            for try await byte in bytes {
                body.append(byte)
                if body.count == 300 { break }
            }
            throw BrainError.provider(status: http.statusCode, message: String(data: body, encoding: .utf8) ?? "")
        }
        for try await text in bytes.lines { try line(text) }
        return host
    }
}
