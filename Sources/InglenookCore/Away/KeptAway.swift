import Foundation

/// What came of something that went on while the person was away, to look over before any of it is used (rule 4).
public enum AwayFinding: Codable, Sendable, Equatable {
    /// What Fix, Find pictures or Check prices found for a collection. The pictures are sealed files of their own.
    case collection(KeptCollectionJob)
    /// The book that was looked up, and what may be it.
    case book(KeptBook, [BookLookUp.Found])
    /// Bank statements as they were read. Only ever with no money lock on.
    case statements([Statement])
    /// Bank statements sealed to the money lock's own key (`MoneyLock.sealing`), and how many there are.
    case behindMoneyLock([Data], count: Int)
    /// Capture's drafts, as `KeptCapture` keeps them: never the picture, the text or a line with a security code.
    case letter(KeptCapture)
    /// The words on each page of a cookery book. Never the photo.
    case recipes([[PrintedLine]], book: String)
    /// Shop prices, by the key of the item on the list.
    case prices([PriceSeen], asked: [PriceQuery])
    /// A brain's idea for something to make, once it has passed the same checks as always, and which children it is for.
    case craft(Craft, children: [FamilyProfile.ID])
    /// A sticker Claude drew, and the words it was asked with.
    case sticker(StickerDrawing, words: String)
    /// The names of foods, each still to be confirmed, and where the photo was of. Never the photo.
    case foods([String], place: FoodPlace, needUsing: Bool)
    /// The foods on a plate, each still to be confirmed, when it was eaten and whose photo it was. Never the photo.
    case plate([KeptPlateFood], eaten: Date, owner: FamilyProfile.ID)
    /// Places for a day out, to choose from.
    case dayOut(DayOutDraft)
    /// What a search for a better deal found, and the words it went with. Never the bill, or what is paid.
    case deal([WebResult], sent: String)
    case question(AwayAnswer)
}

/// What Carry on begins again.
public enum AwayAgain: Codable, Sendable, Equatable {
    case collection(ItemCollection.ID, job: String, only: [CollectionItem.ID]?)
    case question(String)
    case prices
    case book(KeptBook)
    /// The screen it was started from opens, to choose the files or photos again: none of them is kept.
    case screen
}

/// An answer that came after Inglenook had locked, as the brain wrote it: with labels in place of names, and with nothing
/// it proposes done. It is read, and its changes are put up for a tap, once Inglenook is open.
public struct AwayAnswer: Codable, Sendable, Equatable {
    public var question: String
    public var reply: BrainReply
    /// Each label that went, with the words it stands for.
    public var labels: [String: String]
    /// The brain that answered.
    public var brain: BrainSettings
    public var sentTo: String?
    public var sources: [ConnectorID]
    /// It was shown something another person wrote.
    public var sawOthers: Bool
    /// The provider stopped it for want of room (`CutOffReply`).
    public var isCutOff: Bool
    /// A web search's pages, and the answer one of them gave. Nil for an answer from the brain.
    public var results: [WebResult]?
    public var found: WebAnswer?
    /// What was searched for, after the shield.
    public var searched: String?

    public init(question: String, reply: BrainReply, labels: [String: String] = [:], brain: BrainSettings, sentTo: String? = nil,
                sources: [ConnectorID] = [], sawOthers: Bool = true, isCutOff: Bool = false, results: [WebResult]? = nil,
                found: WebAnswer? = nil, searched: String? = nil) {
        self.question = question
        self.reply = reply
        self.labels = labels
        self.brain = brain
        self.sentTo = sentTo
        self.sources = sources
        self.sawOthers = sawOthers
        self.isCutOff = isCutOff
        self.results = results
        self.found = found
        self.searched = searched
    }
}

/// One thing that finished or stopped, waiting to be looked at.
public struct AwayResult: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let kind: AwayKind
    /// What it was about, for its row: a collection's name, the start of a question.
    public var name: String
    public var startedAt: Date
    public var endedAt: Date
    public var total: Int
    public var found: Int
    /// Of what was found, how many wait for a choice.
    public var needsYou: Int
    /// The sources it used. Switching one off deletes what it found.
    public var sources: [ConnectorID]
    /// Why it stopped, or nil when it got to the end.
    public var stop: AwayStop?
    public var finding: AwayFinding?
    public var again: AwayAgain?
    /// A question for the person that it can't go on without, said in place of what was found. Never in the vault: it is
    /// still going on.
    public var asks: String?

    public init(id: UUID = UUID(), kind: AwayKind, name: String, startedAt: Date = Date(), endedAt: Date? = nil, total: Int = 1, found: Int = 0,
                needsYou: Int = 0, sources: [ConnectorID] = [], stop: AwayStop? = nil, finding: AwayFinding? = nil, again: AwayAgain? = nil) {
        self.id = id
        self.kind = kind
        self.name = Self.short(name)
        self.startedAt = startedAt
        self.endedAt = endedAt ?? startedAt
        self.total = total
        self.found = found
        self.needsYou = needsYou
        self.sources = sources
        self.stop = stop
        self.finding = finding
        self.again = again
    }

    /// One line, long enough to know it by.
    static func short(_ words: String) -> String {
        let line = words.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return line.count > 60 ? line.prefix(60).trimmingCharacters(in: .whitespaces) + "\u{2026}" : line
    }

    /// The same one, ended.
    public func ended(_ finding: AwayFinding?, total: Int = 1, found: Int = 0, needsYou: Int = 0, stop: AwayStop? = nil, at now: Date = Date()) -> AwayResult {
        var done = self
        done.finding = finding
        done.total = total
        done.found = found
        done.needsYou = needsYou
        done.stop = stop
        done.endedAt = now
        return done
    }

    /// "10 of 12 found, 2 need you", or why it stopped with what it has.
    public var line: String {
        if let asks { return asks }
        guard let stop else { return counted }
        return finding == nil || found == 0 ? stop.words : "\(stop.words) \(counted) so far."
    }

    private var counted: String {
        let choosing = needsYou == 0 ? "" : needsYou == 1 ? ", 1 needs you" : ", \(needsYou) need you"
        func says(_ one: String, _ many: String) -> String { found == 1 ? "1 \(one)" : "\(found) \(many)" }
        switch kind {
        case .question: return "Answered"
        case .photos: return "Looked through"
        case .craft: return found == 0 ? "No idea came that was right" : "An idea to look at"
        case .sticker: return found == 0 ? "No drawing came that Inglenook will show" : "A drawing to look at"
        case .fridge: return found == 0 ? "No food was named" : says("food to confirm", "foods to confirm")
        // Never which, how much or a figure.
        case .food: return found == 0 ? "No food was found" : says("food to check", "foods to check")
        case .dayOut: return found == 0 ? "Nothing was found" : says("place to look at", "places to look at")
        case .deal: return found == 0 ? "Nothing came back with a page to show" : says("page to look at", "pages to look at")
        case .statement: return says("statement read", "statements read") + (total > found ? ", \(total - found) couldn't be" : "") + choosing
        case .recipes: return says("page read", "pages read") + choosing
        case .letter: return (found == 0 ? "Nothing to add was found" : says("thing found to add", "things found to add")) + choosing
        case .book: return (found == 0 ? "Nothing was found" : says("match", "matches")) + choosing
        case .collection, .prices: return (total > 1 ? "\(found) of \(total) found" : found == 0 ? "Nothing was found" : "Found") + choosing
        }
    }

    /// There is something to open.
    public var hasReview: Bool { finding != nil || asks != nil || (kind == .question && stop == nil) }
    public var canCarryOn: Bool { stop != nil && again != nil }

    /// This one with a later word on it. What is read piece by piece comes piece by piece, each sealed as it is read, so
    /// pages, statements and drafts add up; anything else takes the place of what there was. With nothing more found, what
    /// there was stays.
    func adding(_ later: AwayResult) -> AwayResult {
        var all = later
        all.total = max(total, later.total)
        switch (finding, later.finding) {
        case (nil, _): return later
        case (_, nil):
            all.finding = finding
            all.found = found
            all.needsYou = needsYou
        case (.letter(let before)?, .letter(let more)?):
            // Capture's plain reading and the brain's come one after the other, and are one letter.
            var letter = more
            let have = Set(before.drafts.map(\.id))
            letter.drafts = Array((before.drafts + more.drafts.filter { !have.contains($0.id) }).prefix(CaptureReader.maxDrafts))
            letter.things = before.things ?? more.things
            all.finding = .letter(letter)
            all.found = letter.drafts.count + (letter.things?.count ?? 0)
        case (.statements(let before)?, .statements(let more)?):
            all.finding = .statements(before + more)
            all.found = before.count + more.count
        case (.behindMoneyLock(let before, let count)?, .behindMoneyLock(let more, let further)?):
            all.finding = .behindMoneyLock(before + more, count: count + further)
            all.found = count + further
        case (.recipes(let before, let book)?, .recipes(let more, _)?):
            all.finding = .recipes(before + more, book: book)
            all.found = before.count + more.count
        default: return later
        }
        return all
    }
}

/// What went on while the person was away and hasn't been looked at, in the vault for three days at most, and a question
/// for no longer than conversations are kept. Listed in What
/// Inglenook knows, with Clear (rule 6). It belongs to this device: a copy never carries it.
public struct KeptAway: Codable, Sendable, Equatable {
    public static let lifetime: TimeInterval = 3 * 24 * 60 * 60
    static let most = 20

    public private(set) var results: [AwayResult] = []
    /// The private half of the key that whatever was going on at the last lock seals to.
    public var key: Data?
    /// What was written at the last lock for whatever was going on, until its pieces take its place.
    public var carried: AwayCarried?

    public static let nothing = KeptAway()

    public init() {}

    enum CodingKeys: String, CodingKey { case results, key, carried }

    /// One this build can't read is dropped and the rest kept.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        results = ((try? c.decodeIfPresent([Lenient<AwayResult>].self, forKey: .results)) ?? []).compactMap(\.value)
        key = try? c.decodeIfPresent(Data.self, forKey: .key)
        carried = try? c.decodeIfPresent(AwayCarried.self, forKey: .carried)
    }

    public var isEmpty: Bool { results.isEmpty && key == nil && carried == nil }

    /// Puts one in, in place of what there was of it.
    public mutating func put(_ result: AwayResult) {
        if let index = results.firstIndex(where: { $0.id == result.id }) {
            results[index] = results[index].adding(result)
        } else {
            results.append(result)
            if results.count > Self.most { results.removeFirst(results.count - Self.most) }
        }
    }

    public mutating func remove(_ id: AwayResult.ID) { results.removeAll { $0.id == id } }

    /// What is left of one that was looked at part-way.
    public mutating func leave(_ id: AwayResult.ID, _ finding: AwayFinding, found: Int) {
        guard let index = results.firstIndex(where: { $0.id == id }) else { return }
        results[index].finding = finding
        results[index].found = found
    }

    /// An answer has been put in the conversation, which keeps it from then on.
    public mutating func empty(_ id: AwayResult.ID) {
        guard let index = results.firstIndex(where: { $0.id == id }) else { return }
        results[index].finding = nil
    }

    /// Those that have had their time go, and so do those whose source has been switched off since. A date well in the
    /// future, which only a wrong clock gives, counts as had.
    /// - Parameter keep: how long a conversation is kept. A question's words never stay longer than that.
    public mutating func tidy(_ policy: AccessPolicy, keep: ConversationKeep, now: Date = Date()) {
        results.removeAll { result in
            if result.kind == .question, keep == .untilLock || keep.expired(touchedAt: result.endedAt, now: now) { return true }
            let age = now.timeIntervalSince(result.endedAt)
            return age >= Self.lifetime || age < -60 * 60 || !result.sources.allSatisfy { policy.allows(.read, on: $0) }
        }
    }

    /// Takes out those it is true of.
    mutating func drop(_ unwanted: (AwayResult) -> Bool) { results.removeAll(where: unwanted) }

    /// With a money lock on, no statement's lines are here that its key doesn't close, and none stay that nothing can open.
    mutating func follow(_ lock: MoneyLock?) {
        results.removeAll { result in
            switch result.finding {
            case .statements: lock != nil && lock?.setAside != true
            case .behindMoneyLock: lock == nil
            default: false
            }
        }
    }

    /// Those with nothing still going on, the newest last.
    public func waiting(besides going: AwayQueue = AwayQueue()) -> [AwayResult] { results.filter { !going.contains($0.id) } }

    /// What Settings, What Inglenook knows says about each.
    public var listings: [String] { results.map { $0.name.isEmpty ? $0.line : "\($0.name): \($0.line)" } }
}

extension Vault {
    /// After Face ID: what came while Inglenook was locked, into its own places. The Sent log has its lines, today's
    /// searches are counted, and what was found waits to be looked at. Returns the pictures, to be saved as sealed files.
    /// - Parameter wasClosed: Inglenook was closed since the lock, and what was sealed went with it.
    public mutating func takeInAway(_ pieces: [AwayPiece], wasClosed: Bool = false, now: Date = Date()) -> [(picture: ItemPicture, jpeg: Data)] {
        settleCarried(wasClosed: wasClosed)
        var pictures: [(picture: ItemPicture, jpeg: Data)] = []
        for piece in pieces {
            switch piece {
            case .sent(let record): self.record(record)
            case .ended(let id, let outcome, let bytes, let searches): finishSend(id, outcome: outcome, bytesSent: bytes, searches: searches)
            case .fetched(let run, let host, let purpose, let send, let bytes, let at):
                countPictureFetch(run, host: host, purpose: purpose, send: send, bytes: bytes, at: at)
            case .searched(let count, let at): webSearch.count(count, on: at)
            case .picture(let picture, let jpeg): pictures.append((picture, jpeg))
            case .result(let result): away.put(result)
            }
        }
        away.key = nil
        settleAway(now: now)
        return pictures
    }

    /// After any change to the vault: what has had its time, or lost its source or its lock, goes.
    public mutating func settleAway(now: Date = Date()) {
        guard !away.results.isEmpty else { return }
        away.tidy(policy, keep: app.keepConversations, now: now)
        away.follow(moneyLock)
        away.followFoodPhotos(of: FoodPhotos.person(in: profiles)?.id, numbersHidden: healthPlan.numbersHidden)
        away.followDaysOut(outings, people: Set(profiles.people.map(\.id)), now: now, calendar: .current)
    }

    /// What a collection's job may go on with while Inglenook is locked, taken as it locks: the switches for web search and
    /// product pictures, the brain that searches with this person's own key for it, how many searches are left, and the
    /// sites agreed to. Nothing else of the vault is in it, and it goes with the job. Nil when it would go through the
    /// family's key, whose month can't be counted while this is locked.
    public func handedToCollectionJob() -> Vault? {
        let settings = brain(for: .ask)
        guard keyPayer(for: settings.kind) != .family else { return nil }
        var given = Vault()
        for id in [ConnectorID.webSearch, .productPictures] where policy.grant(for: id) != .off { given.policy.set(policy.grant(for: id), for: id) }
        given.brain = settings
        given.setBrainKey(ownBrainKey(for: settings.kind), for: settings.kind)
        // With the month's amount already in it, so none of the amounts have to be.
        given.webSearch = searchLimits
        given.pictureSites = pictureSites
        return given
    }
}

extension HomeCard {
    /// What finished or stopped while the person was away. It waits for them, so it leads the cards, and never counts as due.
    public static func away(_ results: [AwayResult]) -> HomeCard? {
        guard let newest = results.map(\.endedAt).max() else { return nil }
        let reason = results.contains { $0.stop == nil } ? "Something you started has finished." : "Something you started stopped before it was done."
        return HomeCard(.aside(.away), .decision, when: .today, reason: reason, since: newest, leads: true)
    }
}
