import CoreGraphics
import Foundation
import InglenookCore
import Observation

// Story books (Michael's decision, 1 Jan 2027): a story about the family's own story friends, in words only. The rules
// and the order of the checks are in `InglenookCore` (`StoryWriter`, `StorySafety`): this shows the words that go,
// sends them and keeps what passed. If a check fails or can't run there is no story, and nothing here goes round that.

/// One story being made. In memory only, and it goes as Inglenook locks: it doesn't go on without you.
@MainActor @Observable
final class StoryMaking {
    static let shared = StoryMaking()

    /// The exact words about to go, for the sheet that shows them.
    struct Going: Identifiable {
        let id = UUID()
        let words: String
        /// Lines about a friend that stay here.
        let keptBack: Int
        let recipient: String
        /// Apple's model couldn't finish, so Inglenook checked them itself.
        let isOurCheck: Bool
        fileprivate var answer: CheckedContinuation<Bool, Never>?

        fileprivate init(words: String, keptBack: Int, recipient: String, isOurCheck: Bool = false, answer: CheckedContinuation<Bool, Never>?) {
            self.words = words
            self.keptBack = keptBack
            self.recipient = recipient
            self.isOurCheck = isOurCheck
            self.answer = answer
        }

        #if DEBUG
        /// Invented, for a picture of the sheet.
        static let shot = Going(words: "Friend A: a hedgehog who drives a bus. Never changes: one red welly, left foot.\nWhere: the top of a windy hill", keptBack: 1,
                                recipient: "Claude", answer: nil)
        #endif
    }

    /// What is happening, in words for the screen. Nil when nothing is.
    fileprivate(set) var doing: String?
    fileprivate(set) var ways: [String] = []
    fileprivate(set) var problem: String?
    /// The same again with Apple's AI on this device, where the check before a send couldn't finish. Nil otherwise.
    fileprivate(set) var onDeviceInstead: (@MainActor () -> Void)?
    /// The person chose that for the story being made, and for no other.
    fileprivate(set) var isOnDevice = false
    /// The problem is words a grown-up may want to ask about.
    fileprivate(set) var isWorry = false
    fileprivate(set) var going: Going?
    /// The story that was kept, to be read first.
    fileprivate(set) var made: HomeStory.ID?
    /// What the ways were thought of for. Something changed since means they are for another story.
    fileprivate(set) var wish: StoryWish?
    /// The AI that was shown to the person with its words. Another is shown them again.
    @ObservationIgnored fileprivate var shownTo: BrainKind?
    /// The typed words the person read and sent after Inglenook's own check of them.
    @ObservationIgnored fileprivate var readByPerson: [String]?
    @ObservationIgnored fileprivate var work: Task<Void, Never>?
    /// Which piece of work is the one on screen, so one that was stopped can't write over the next.
    @ObservationIgnored fileprivate var turn = 0
    /// Pictures being painted (`AppModel+StoryPaint`), which go the same way.
    let painting = StoryPaintDesk()

    var isWorking: Bool { doing != nil }

    /// The answer on the sheet. Closing it any other way is No.
    func answer(_ send: Bool) {
        guard let going else { return }
        self.going = nil
        going.answer?.resume(returning: send)
    }

    /// Stops what is under way and forgets it.
    func clear() {
        painting.clear()
        turn += 1
        work?.cancel()
        work = nil
        answer(false)
        doing = nil
        ways = []
        problem = nil
        onDeviceInstead = nil
        isOnDevice = false
        isWorry = false
        made = nil
        wish = nil
        shownTo = nil
        readByPerson = nil
    }

    fileprivate func show(_ words: String, keptBack: Int, recipient: String, isOurCheck: Bool) async -> Bool {
        answer(false)
        return await withCheckedContinuation { going = Going(words: words, keptBack: keptBack, recipient: recipient, isOurCheck: isOurCheck, answer: $0) }
    }
}

extension AppModel {
    var storyMaking: StoryMaking { .shared }

    /// Which AI writes: the one chosen for questions where it may be told about the friends, or else Apple's on this
    /// device. Never another company's.
    var storyBrain: BrainSettings {
        // A UI test has no AI and sends nothing: its answers are `HomeStorySeed`.
        guard !isUITest else { return .onDevice }
        if storyMaking.isOnDevice { return .onDevice }
        let chosen = brain(for: .ask)
        return vault.storyProblem(with: chosen.kind) == nil || !canRun(.onDevice) ? chosen : .onDevice
    }

    /// Thinks of ways a story could go, for the child to pick from.
    func findStoryWays(_ wish: StoryWish) {
        makeStory("Thinking of ways it could go") { [weak self] in
            guard let self else { return }
            let (ask, safety) = try self.storyAsk(wish)
            let settings = self.storyBrain
            try await self.agreeToStory(ask.ideas, typed: ask.typed, ask: ask, settings: settings)
            let ways = try await StoryWriter(ask, safety: safety, send: self.storySend(settings, typed: ask.typed)).ways()
            try Task.checkCancellation()
            self.storyMaking.ways = ways
            self.storyMaking.wish = wish
            self.storyMaking.shownTo = settings.kind
        }
    }

    /// Writes the one its ways were thought of for, checks it and keeps it for a grown-up to read.
    /// - Parameter own: true for a way the child said, whose words are shown before they go.
    func writeStory(way: String, own: Bool) {
        guard let wish = storyMaking.wish else { return }
        makeStory("Writing it, then checking it") { [weak self] in
            guard let self else { return }
            let (ask, safety) = try self.storyAsk(wish)
            if let refusal = safety.refuses(way) { throw refusal }
            let settings = self.storyBrain
            // One the AI thought of is its own words.
            let typed = ask.typed(way: own ? way : nil)
            let isNew = own || self.storyMaking.shownTo != settings.kind
            try await self.agreeToStory(isNew ? ask.user(way: way) : nil, typed: typed, ask: ask, settings: settings, mostWords: ask.mostWords)
            let draft = try await StoryWriter(ask, safety: safety, send: self.storySend(settings, typed: typed)).story(way: way)
            try Task.checkCancellation()
            guard self.state == .unlocked else { throw LockedMeanwhile() }
            var made: HomeStory.ID?
            if let why = self.changeStoryFriends({ made = try $0.keep(draft, wish: ask.wish, brain: settings.kind.name, now: Date()) }) {
                self.storyMaking.problem = why
                return
            }
            self.storyMaking.made = made
        }
    }

    /// The grown-up's yes to the words as they are on the screen. Returns why not, or nil once it is on the shelf.
    func approveStory(_ id: HomeStory.ID, title: String, pages: [String], remembering: [HomeStory.Remembered]) -> String? {
        guard let story = vault.storyFriends.story(id) else { return StoryFriendProblem.storyGone.errorDescription }
        let safety = vault.storySafety(for: story)
        return changeStoryFriends {
            try $0.approve(id, title: title, pages: pages, remembering: remembering, safety: safety, now: Date())
        }
    }

    // MARK: One at a time

    private func makeStory(_ doing: String, _ work: @escaping @MainActor () async throws -> Void) {
        let making = storyMaking
        guard mayKeepStoryFriends, !making.isWorking else { return }
        making.turn += 1
        let turn = making.turn
        making.doing = doing
        making.problem = nil
        making.isWorry = false
        making.onDeviceInstead = nil
        making.made = nil
        making.work = Task {
            var problem: String?, isWorry = false, wasStopped = false
            do { try await work() } catch is CancellationError {} catch {
                problem = self.storyProblem(error)
                isWorry = error as? StoryRefusal == .worry
                switch error as? CloudShieldStop {
                case .modelFailed, .modelUnavailable, .tooLong: wasStopped = true
                default: break
                }
            }
            guard making.turn == turn else { return }
            if wasStopped, self.canRun(.onDevice) {
                making.onDeviceInstead = { [weak self] in
                    making.isOnDevice = true
                    self?.makeStory(doing, work)
                }
            }
            if let problem { making.problem = problem }
            making.isWorry = isWorry
            making.doing = nil
            making.work = nil
        }
    }

    private func storyProblem(_ error: Error) -> String {
        switch error {
        case is StoryRefusal, is StoryWishProblem, is StoryFriendProblem, is StoryNotSent, is CloudShieldStop, is ConsentError, is CostNotAgreed, is LockedMeanwhile, is FamilyKeyStopped:
            error.localizedDescription
        default:
            BrainRouting.reason(error, brain: storyBrain)
        }
    }

    private struct StoryNotSent: LocalizedError {
        let why: String
        var errorDescription: String? { why }
    }

    private func storyAsk(_ wish: StoryWish) throws -> (ask: StoryAsk, safety: StorySafety) {
        guard state == .unlocked else { throw LockedMeanwhile() }
        guard vault.storyFriends.stories.count < StoryFriends.mostStories else { throw StoryFriendProblem.tooManyStories }
        let safety = vault.storySafety(for: wish)
        return (try StoryAsk(wish, friends: vault.storyFriends, safety: safety, isShort: storyBrain.kind == .onDevice), safety)
    }

    // MARK: Before anything goes

    /// What has to be agreed first, one sheet after another: this AI, the words, and what it may cost.
    /// - Parameter words: shown as they will go. Nil when there is nothing new in them to show.
    /// - Parameter mostWords: how long the story may be, for its cost. None for the ways.
    private func agreeToStory(_ words: String?, typed: [String], ask: StoryAsk, settings: BrainSettings, mostWords: Int = 0) async throws {
        if let why = vault.storyProblem(with: settings.kind) { throw StoryNotSent(why: why) }
        guard !isUITest else { return }
        try checkReady(settings)
        guard settings.kind.leavesDevice else { return }
        let mark = openMark
        let asked = vault.needsCloudConsent(for: settings)
        try await requireConsent(from: .inPlace, settings: settings)
        if let words {
            // One sheet has to be gone before another can open.
            if asked { try await Task.sleep(for: .milliseconds(450)) }
            let clean = try await vault.storyShield.withStandIn.clean(CloudWords(question: words, theirs: typed), model: shieldStep)
            guard stillOpen(mark) else { throw LockedMeanwhile() }
            let send = await storyMaking.show(clean.words.question, keptBack: ask.linesKeptBack, recipient: settings.kind.noun, isOurCheck: clean.usedStandIn)
            guard stillOpen(mark) else { throw LockedMeanwhile() }
            guard send else { throw CancellationError() }
            if clean.usedStandIn { storyMaking.readByPerson = typed }
        }
        try await agreeCost(settings, CostEstimate.story(characters: ask.ideas.count, words: mostWords))
        guard stillOpen(mark) else { throw LockedMeanwhile() }
    }

    // MARK: Each request

    private func storySend(_ settings: BrainSettings, typed: [String]) -> StoryWriter.Send {
        let mark = openMark
        return { [weak self] system, user in
            guard let self else { throw CancellationError() }
            return try await self.sendStory(system, user, typed: typed, settings: settings, mark: mark)
        }
    }

    /// One request and its plain answer. Everything about it is looked at again as it goes: the source, what was
    /// agreed, and the words, which go through the shield every time.
    private func sendStory(_ system: String, _ user: String, typed: [String], settings: BrainSettings, mark: LockWatch.Mark) async throws -> String {
        try Task.checkCancellation()
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        #if DEBUG
        // No network in UI tests: an invented answer, read and checked as any other.
        if isUITest { return HomeStorySeed.answer(to: system) }
        #endif
        if settings.kind == .onDevice {
            let answer = try await OnDeviceBrain.respond(system: system, user: user)
            guard stillOpen(mark) else { throw LockedMeanwhile() }
            return answer
        }
        let clean = try await vault.storyShield.withStandIn.clean(CloudWords(question: user, theirs: typed), model: shieldStep)
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        // Inglenook's own check of these typed words was read before the first request. For any other, they are read now.
        if clean.usedStandIn, storyMaking.readByPerson != typed {
            guard await storyMaking.show(clean.words.question, keptBack: 0, recipient: settings.kind.noun, isOurCheck: true) else { throw CancellationError() }
            guard stillOpen(mark) else { throw LockedMeanwhile() }
            storyMaking.readByPerson = typed
        }
        // Story books may have been switched off while this was written or checked.
        if let why = vault.storyProblem(with: settings.kind) { throw StoryNotSent(why: why) }
        try checkConsentStillCovers(settings)
        var request = try BrainRequest.make(settings: settings, apiKey: vault.brainKey(for: settings.kind),
                                            system: [system, clean.note].compactMap { $0 }.joined(separator: "\n\n"), user: clean.words.question,
                                            claudeMaxTokens: StoryAsk.mostTokens)
        // Nothing comes until all of it is written, and a long book takes some minutes.
        request.timeoutInterval = 300
        let sending = request, networkGuard = vault.networkGuard(sendingTo: settings)
        let sent = try await logged(EgressRecord(host: request.url?.host ?? "", purpose: StoryAsk.purpose, sources: [.storyBooks],
                                                 bytesSent: request.httpBody?.count ?? 0, removed: clean.removed)) {
            try await counted(sending, networkGuard: networkGuard, for: .storyBooks)
        }
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        guard !BrainRequest.wasCutOff(sent.data, kind: settings.kind) else { throw StoryRefusal.unreadable }
        return CloudShield.restoringInJSON(StoryAsk.restoring(clean)).unmasking(try BrainRequest.text(from: sent.data, kind: settings.kind))
    }
}

#if DEBUG
/// Invented answers for UI tests and pictures.
enum HomeStorySeed {
    static let pages = ["Friend A parked the bus on top of a windy hill.", "The bus gave one small cough, and would not start.",
                        "So Friend A asked the wind for help, very politely.", "Whoosh! The bus rolled all the way home, and everyone was safe, happy and fast asleep."]

    /// More for a page, so that one is as full as a real one.
    static let longer = "The wind was round and kind, and smelled of toast. It pushed from behind while the sheep walked alongside, humming a tune about wheels. "
        + "Every so often the bus gave a little hop, and the one red welly on the front seat hopped too."

    /// A plain hill under a plain sky, in the shape a painted picture comes in.
    static var picture: CGImage? {
        guard let context = CGContext(data: nil, width: 1_024, height: 768, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(red: 0.74, green: 0.86, blue: 0.92, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 1_024, height: 768))
        context.setFillColor(red: 0.45, green: 0.65, blue: 0.42, alpha: 1)
        context.fillEllipse(in: CGRect(x: -200, y: -500, width: 1_424, height: 900))
        return context.makeImage()
    }

    static func answer(to system: String) -> String {
        if system.contains("{\"ok\": true}") { return "{\"ok\": true}" }
        if system.contains("{\"ways\"") {
            return "{\"ways\": [\"Friend A asks the wind for help.\", \"Friend A sings until the bus wakes up.\", \"Friend A finds a friendly cow to push.\"]}"
        }
        let list = pages.map { "\"\($0)\"" }.joined(separator: ", ")
        return "{\"title\": \"The Bus and the Wind\", \"pages\": [\(list)], \"remember\": [{\"who\": \"Friend A\", \"what\": \"The wind is a friend\"}]}"
    }
}
#endif
