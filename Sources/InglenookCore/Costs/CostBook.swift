import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// What brains on the user's own keys have cost, and the limits set on it (Michael, 30 Dec 2026). It is
// Inglenook's own sum, from what each answer said it used and the prices in `ModelPrices`: the provider's own
// page is the bill. A use holds the time, what it was for, the model, the tokens and the cost, and never a
// word of what was asked. In the vault only, listed in What Inglenook knows with Clear, and never outside
// Inglenook. Amounts are whole numbers of millionths of a US dollar.

/// What something sent to a brain was for.
public enum CostFeature: String, Codable, Sendable, CaseIterable {
    case questions, webSearch, building, collections, photos, meals, prices, capture, skills, sitWithMe, breakDown, checkIns, places
    case deals, stickers, noticed, placeLogos, storyBooks, storyPictures, workouts, other

    /// One this version doesn't know, from a newer one on another device, still counts.
    init(kept: String) { self = CostFeature(rawValue: kept) ?? .other }

    public init(from decoder: Decoder) throws { self.init(kept: try decoder.singleValueContainer().decode(String.self)) }

    public init(_ feature: BrainFeature) {
        self = switch feature {
        case .ask, .mail: .questions
        case .breakDown: .breakDown
        case .checkInSuggestions: .checkIns
        case .mealIdeas: .meals
        case .skills: .skills
        case .sitWithMe: .sitWithMe
        case .capture: .capture
        case .priceChecks: .prices
        }
    }

    public var name: String {
        switch self {
        case .questions: "Questions"
        case .webSearch: "Web searches"
        case .building: "Adding with AI"
        case .collections: "Collections"
        case .photos: "Photos of food"
        case .meals: "Meals"
        case .prices: "Price checks"
        case .capture: "Capture"
        case .skills: "Skills"
        case .sitWithMe: "Sit with me"
        case .breakDown: "Breaking things down"
        case .checkIns: "Check-ins"
        case .places: "Sorting places"
        case .placeLogos: "Logos for places"
        case .deals: "Better deals"
        case .stickers: "New stickers"
        case .storyBooks: "Story books"
        case .storyPictures: "Painted pictures"
        case .workouts: "Workout plans"
        case .noticed: "What have you noticed?"
        case .other: "Something else"
        }
    }

    /// The feature whose brain is chosen in Settings, for a suggestion to change it. Nil where there is no choice.
    public var brainFeature: BrainFeature? {
        switch self {
        case .questions, .webSearch, .building, .collections, .deals, .noticed, .storyBooks, .workouts: .ask
        case .meals: .mealIdeas
        case .prices: .priceChecks
        case .capture: .capture
        case .skills: .skills
        case .sitWithMe: .sitWithMe
        case .breakDown: .breakDown
        case .checkIns: .checkInSuggestions
        case .photos, .places, .placeLogos, .stickers, .storyPictures, .other: nil
        }
    }
}

/// One use of a brain on the user's own key. No words of it are kept, and nothing that says who asked.
public struct CostUse: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var at: Date
    /// The day it was, where the device was then.
    public var day: String
    public var what: CostFeature
    public var kind: BrainKind
    public var model: String
    public var tokensIn: Int
    public var tokensOut: Int
    public var searches: Int
    /// Nil when the model has no known price.
    public var cost: Int?
    /// Some of it was worked out and not reported, or the price is for a model whose name moves.
    public var isEstimate: Bool

    public init(id: UUID = UUID(), at: Date, day: CostDay, what: CostFeature, kind: BrainKind, model: String, tokensIn: Int, tokensOut: Int,
                searches: Int = 0, cost: Int?, isEstimate: Bool = false) {
        self.id = id
        self.at = at
        self.day = day.key
        self.what = what
        self.kind = kind
        self.model = model
        self.tokensIn = tokensIn
        self.tokensOut = tokensOut
        self.searches = searches
        self.cost = cost
        self.isEstimate = isEstimate
    }
}

/// A sum of uses.
public struct CostSum: Sendable, Equatable {
    public var uses = 0
    public var cost = 0
    /// How many of the uses were estimated, and how many have no known price and are not in `cost`.
    public var estimates = 0
    public var unpriced = 0

    public init(uses: Int = 0, cost: Int = 0, estimates: Int = 0, unpriced: Int = 0) {
        self.uses = uses
        self.cost = cost
        self.estimates = estimates
        self.unpriced = unpriced
    }

    public mutating func add(_ other: CostSum) { self = self + other }

    static func + (left: CostSum, right: CostSum) -> CostSum {
        CostSum(uses: left.uses + right.uses, cost: left.cost + right.cost, estimates: left.estimates + right.estimates,
                unpriced: left.unpriced + right.unpriced)
    }

    /// Kept short, since there are 13 months of them.
    init?(kept: String) {
        let parts = kept.split(separator: ",").map { Int($0) ?? -1 }
        guard parts.count >= 4, parts.allSatisfy({ $0 >= 0 }) else { return nil }
        self.init(uses: parts[0], cost: parts[1], estimates: parts[2], unpriced: parts[3])
    }

    var kept: String { "\(uses),\(cost),\(estimates),\(unpriced)" }
}

/// The sum of one feature, model, day or month.
public struct CostPart<Of: Hashable & Sendable>: Sendable, Equatable, Identifiable {
    public var of: Of
    public var sum: CostSum
    public var id: Of { of }

    public init(_ of: Of, _ sum: CostSum) {
        self.of = of
        self.sum = sum
    }
}

/// What one device used, by day. Only that device ever writes it, so two devices never count one use twice.
public struct DeviceCosts: Codable, Sendable, Equatable {
    /// "Sam's iPad".
    public var name: String
    /// A mark for the key it uses with each brain, to tell whether two devices share one. Never the key.
    public var keys: [String: String]
    /// By day, then by brain, model and what it was for: "claude/claude-sonnet-5-5/questions".
    var days: [String: [String: String]]

    init(name: String = "", keys: [String: String] = [:], days: [String: [String: String]] = [:]) {
        self.name = name
        self.keys = keys
        self.days = days
    }

    static func line(_ kind: BrainKind, _ model: String, _ what: String) -> String {
        "\(kind.rawValue)/\(model.replacingOccurrences(of: "/", with: "-"))/\(what)"
    }

    static func parts(_ line: String) -> (kind: String, model: String, what: String)? {
        let parts = line.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        return parts.count == 3 ? (parts[0], parts[1], parts[2]) : nil
    }

    mutating func add(_ sum: CostSum, to line: String, on day: String) {
        let had = days[day]?[line].flatMap(CostSum.init(kept:)) ?? CostSum()
        days[day, default: [:]][line] = (had + sum).kept
    }
}

public struct CostBook: Codable, Sendable, Equatable {
    /// How long each is kept.
    public static let useDays = 35, months = 13
    /// Older days are kept without the model, so that 13 months of several devices stay small enough to sync.
    static let modelDays = 62

    /// The limits for each key, by brain.
    public private(set) var limits: [String: CostLimits]
    /// The price typed in for a model Inglenook doesn't know, by "gemini/gemini-next".
    public private(set) var typed: [String: TypedPrice]
    /// By a random id for each device.
    public private(set) var devices: [String: DeviceCosts]
    /// When it was last cleared, on any of the devices.
    public private(set) var clearedAt: Date?

    // This device's alone, never sent to another (`OwnDeviceSection.stays`).

    /// Which of `devices` is this one. Nil until something has been counted here.
    public private(set) var device: String?
    /// Single uses on this device, newest first.
    public private(set) var uses: [CostUse]
    /// The day someone chose to carry on past today's share, by brain.
    var carriedOn: [String: String]
    /// The day the quiet line about most of today's share was shown, by brain.
    var warned: [String: String]

    public static let empty = CostBook()

    init() {
        limits = [:]
        typed = [:]
        devices = [:]
        clearedAt = nil
        device = nil
        uses = []
        carriedOn = [:]
        warned = [:]
    }

    enum CodingKeys: String, CodingKey { case limits, typed, devices, clearedAt, device, uses, carriedOn, warned }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // One limit this version can't read goes, and the others still hold.
        limits = ((try? c.decodeIfPresent([String: Lenient<CostLimits>].self, forKey: .limits)) ?? [:]).compactMapValues(\.value)
        typed = (try? c.decodeIfPresent([String: TypedPrice].self, forKey: .typed)) ?? [:]
        devices = (try? c.decodeIfPresent([String: DeviceCosts].self, forKey: .devices)) ?? [:]
        clearedAt = try? c.decodeIfPresent(Date.self, forKey: .clearedAt)
        device = try? c.decodeIfPresent(String.self, forKey: .device)
        // One this version can't read, such as a brain from a newer one, goes and the rest stay.
        uses = ((try? c.decodeIfPresent([Lenient<CostUse>].self, forKey: .uses)) ?? []).compactMap(\.value)
        carriedOn = (try? c.decodeIfPresent([String: String].self, forKey: .carriedOn)) ?? [:]
        warned = (try? c.decodeIfPresent([String: String].self, forKey: .warned)) ?? [:]
    }

    /// Nothing counted and nothing set.
    public var isEmpty: Bool { limits.isEmpty && typed.isEmpty && !hasCounted }
    /// Something has been counted, on any device.
    public var hasCounted: Bool { !uses.isEmpty || devices.values.contains { !$0.days.isEmpty } }

    // MARK: Counting

    /// Counts one use on this device.
    /// - Parameter keyMark: from `CostBook.mark(of:)`.
    /// - Parameter deviceName: what this device is called on the person's others.
    public mutating func record(_ use: CostUse, keyMark: String?, deviceName: String) {
        let id = device ?? UUID().uuidString
        device = id
        var mine = devices[id] ?? DeviceCosts()
        mine.name = deviceName
        if let keyMark { mine.keys[use.kind.rawValue] = keyMark }
        mine.add(CostSum(uses: 1, cost: use.cost ?? 0, estimates: use.isEstimate ? 1 : 0, unpriced: use.cost == nil ? 1 : 0),
                 to: DeviceCosts.line(use.kind, use.model, use.what.rawValue), on: use.day)
        devices[id] = mine
        // One held while Inglenook was locked may be older than the last.
        let place = uses.firstIndex { $0.at <= use.at } ?? uses.endIndex
        uses.insert(use, at: place)
    }

    /// A short mark that is the same for the same key and says nothing of it: a key is long and random, so
    /// eight characters of its hash can't be worked back.
    public static func mark(of key: String?) -> String? {
        guard let key = key?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else { return nil }
        return SHA256.hash(data: Data(("inglenook-cost-v1" + key).utf8)).prefix(4).map { String(format: "%02x", $0) }.joined()
    }

    /// Drops what has had its time. Only this device's days are folded, since only it writes them.
    public mutating func dropOld(now: Date, calendar: Calendar) {
        let today = CostDay(now, calendar: calendar)
        let oldestUse = today.adding(-(Self.useDays - 1)).key
        uses.removeAll { $0.day < oldestUse }
        let month = today.parts, whole = month.year * 12 + month.month - 1 - (Self.months - 1)
        let oldestDay = CostDay(year: whole / 12, month: whole % 12 + 1, day: 1).key
        devices = devices.mapValues { costs in
            var costs = costs
            costs.days = costs.days.filter { $0.key >= oldestDay }
            return costs
        }
        // A device with nothing left, such as one given away long ago, goes from the list.
        devices = devices.filter { $0.key == device || !$0.value.days.isEmpty }
        carriedOn = carriedOn.filter { $0.value == today.key }
        warned = warned.filter { $0.value == today.key }
        guard let device, var mine = devices[device] else { return }
        let folds = today.adding(-Self.modelDays).key
        for (day, lines) in mine.days where day < folds {
            guard lines.keys.contains(where: { DeviceCosts.parts($0)?.model.isEmpty == false }) else { continue }
            mine.days[day] = [:]
            for (line, kept) in lines {
                guard let parts = DeviceCosts.parts(line), let sum = CostSum(kept: kept) else { continue }
                mine.add(sum, to: "\(parts.kind)//\(parts.what)", on: day)
            }
        }
        devices[device] = mine
    }

    /// Clear, in What Inglenook knows: every use and every day's total, here and, as they next sync, on this
    /// person's other devices. The limits and typed prices stay.
    public mutating func clear(now: Date) {
        let mine = device.flatMap { devices[$0] }
        uses = []
        devices = [:]
        if let device, let mine { devices[device] = DeviceCosts(name: mine.name, keys: mine.keys) }
        clearedAt = now
        warned = [:]
    }

    // MARK: Several devices

    /// What an encrypted copy, or another of this person's devices, is given: the totals of each device, the
    /// limits and the typed prices. Not which device this is, or two would write as one.
    var forAnotherDevice: CostBook {
        var copy = self
        copy.device = nil
        copy.uses = []
        copy.carriedOn = [:]
        copy.warned = [:]
        return copy
    }

    /// This book once what arrived from another device is in it. This device's own days are only ever its own to
    /// change, so the ones here stand, unless they were cleared on the other.
    func taking(_ arrived: CostBook) -> CostBook {
        var next = arrived
        next.device = device
        next.uses = uses
        next.carriedOn = carriedOn
        next.warned = warned
        if let device { next.devices[device] = devices[device] }
        let wasCleared = (arrived.clearedAt ?? .distantPast) > (clearedAt ?? .distantPast)
        if wasCleared, let cleared = arrived.clearedAt {
            next.uses.removeAll { $0.at <= cleared }
            // What has been used since still counts.
            if let device, let mine = devices[device] {
                next.devices[device] = DeviceCosts(name: mine.name, keys: mine.keys)
                for use in next.uses {
                    next.devices[device]?.add(CostSum(uses: 1, cost: use.cost ?? 0, estimates: use.isEstimate ? 1 : 0, unpriced: use.cost == nil ? 1 : 0),
                                              to: DeviceCosts.line(use.kind, use.model, use.what.rawValue), on: use.day)
                }
            }
        }
        next.clearedAt = [clearedAt, arrived.clearedAt].compactMap { $0 }.max()
        return next
    }

    /// After an encrypted copy is put back: this device's own, with the days of any device it hasn't heard of,
    /// and the copy's limits where none are set here.
    public func restoring(_ copy: CostBook) -> CostBook {
        var next = self
        if (clearedAt ?? .distantPast) <= (copy.clearedAt ?? .distantPast) || devices.isEmpty {
            next.devices.merge(copy.devices) { mine, _ in mine }
        }
        next.limits.merge(copy.limits) { mine, _ in mine }
        next.typed.merge(copy.typed) { mine, _ in mine }
        return next
    }

    /// One device whose use may count towards a key's limits.
    public struct Counted: Sendable, Equatable, Identifiable {
        public var id: String
        public var name: String
        public var isThisOne: Bool
        /// False when it uses another key, so what it spends is on another bill.
        public var isCounted: Bool
    }

    /// The devices that have used this brain, this one first.
    public func counted(for kind: BrainKind) -> [Counted] {
        let here = device.flatMap { devices[$0]?.keys[kind.rawValue] }
        return devices.compactMap { id, one -> Counted? in
            let isThisOne = id == device
            guard isThisOne || one.keys[kind.rawValue] != nil else { return nil }
            return Counted(id: id, name: one.name, isThisOne: isThisOne, isCounted: isThisOne || here == nil || one.keys[kind.rawValue] == here)
        }.sorted { ($0.isThisOne ? 0 : 1, $0.name, $0.id) < ($1.isThisOne ? 0 : 1, $1.name, $1.id) }
    }

    // MARK: Adding up

    /// One line of one day, on one device that counts.
    func each(_ kind: BrainKind, from first: CostDay, before next: CostDay, _ body: (_ day: String, _ model: String, _ what: CostFeature, CostSum) -> Void) {
        let range = first.key..<max(next.key, first.key)
        for one in counted(for: kind) where one.isCounted {
            for (day, lines) in devices[one.id]?.days ?? [:] where range.contains(day) {
                for (line, kept) in lines {
                    guard let parts = DeviceCosts.parts(line), parts.kind == kind.rawValue, let sum = CostSum(kept: kept) else { continue }
                    body(day, parts.model, CostFeature(kept: parts.what), sum)
                }
            }
        }
    }

    /// From one day to the day before another.
    public func sum(_ kind: BrainKind, from first: CostDay, before next: CostDay) -> CostSum {
        var all = CostSum()
        each(kind, from: first, before: next) { all = all + $3 }
        return all
    }

    public func byFeature(_ kind: BrainKind, from first: CostDay, before next: CostDay) -> [CostPart<CostFeature>] {
        var sums: [CostFeature: CostSum] = [:]
        each(kind, from: first, before: next) { sums[$2] = (sums[$2] ?? CostSum()) + $3 }
        return sums.map { CostPart($0.key, $0.value) }.sorted { ($1.sum.cost, $0.of.name) < ($0.sum.cost, $1.of.name) }
    }

    /// By model. An older day has none, and comes back as "".
    public func byModel(_ kind: BrainKind, from first: CostDay, before next: CostDay) -> [CostPart<String>] {
        var sums: [String: CostSum] = [:]
        each(kind, from: first, before: next) { sums[$1] = (sums[$1] ?? CostSum()) + $3 }
        return sums.map { CostPart($0.key, $0.value) }.sorted { ($1.sum.cost, $0.of) < ($0.sum.cost, $1.of) }
    }

    /// Each day something was used, newest first.
    public func byDay(_ kind: BrainKind, from first: CostDay, before next: CostDay) -> [CostPart<CostDay>] {
        var sums: [String: CostSum] = [:]
        each(kind, from: first, before: next) { sums[$0] = (sums[$0] ?? CostSum()) + $3 }
        return sums.compactMap { key, sum in CostDay(key: key).map { CostPart($0, sum) } }.sorted { $0.of > $1.of }
    }

    /// The first day anything was counted.
    func firstDay(_ kind: BrainKind) -> CostDay? {
        counted(for: kind).filter(\.isCounted).flatMap { one in
            (devices[one.id]?.days ?? [:]).filter { $0.value.keys.contains { $0.hasPrefix(kind.rawValue + "/") } }.keys
        }.min().flatMap(CostDay.init(key:))
    }

    /// Single uses of one day on this device, newest first.
    public func uses(of kind: BrainKind, on day: CostDay) -> [CostUse] {
        uses.filter { $0.kind == kind && $0.day == day.key }
    }

    // MARK: Limits and prices

    public func limits(for kind: BrainKind) -> CostLimits { limits[kind.rawValue] ?? CostLimits() }

    public mutating func setLimits(_ new: CostLimits, for kind: BrainKind) {
        guard kind.usesYourKey else { return }
        limits[kind.rawValue] = new == CostLimits() ? nil : new
        // The question was about the old amount.
        warned[kind.rawValue] = nil
    }

    /// What a model costs on a day: the known price, or the one typed in.
    public func price(_ model: String, kind: BrainKind, on day: CostDay) -> ModelPrice? {
        ModelPrices.price(model, kind: kind, on: day) ?? typed[Self.name(model, kind)].map { $0.price(model, kind: kind) }
    }

    public mutating func setPrice(_ price: TypedPrice?, for model: String, kind: BrainKind) {
        guard kind.usesYourKey, !ModelPrices.plainName(model).isEmpty else { return }
        typed[Self.name(model, kind)] = price
    }

    public func typedPrice(_ model: String, kind: BrainKind) -> TypedPrice? { typed[Self.name(model, kind)] }

    private static func name(_ model: String, _ kind: BrainKind) -> String { "\(kind.rawValue)/\(ModelPrices.plainName(model))" }

    /// What an answer cost: by the model that wrote it, or else the one asked for, which makes it a guess.
    /// Nil when neither has a price.
    public func cost(of usage: AnswerUsage, askedFor model: String, kind: BrainKind, on day: CostDay) -> (cost: Int, isEstimate: Bool)? {
        if let wrote = usage.model, let known = price(wrote, kind: kind, on: day) {
            return (cost: known.cost(of: usage), isEstimate: usage.isEstimate || known.isMoving)
        }
        guard let known = price(model, kind: kind, on: day) else { return nil }
        return (cost: known.cost(of: usage), isEstimate: usage.isEstimate || known.isMoving || usage.model != nil)
    }

    /// One use, priced, ready to record.
    public func use(_ usage: AnswerUsage, for what: CostFeature, askedFor model: String, kind: BrainKind, at now: Date, calendar: Calendar) -> CostUse {
        let day = CostDay(now, calendar: calendar)
        let priced = cost(of: usage, askedFor: model, kind: kind, on: day)
        return CostUse(at: now, day: day, what: what, kind: kind, model: ModelPrices.plainName(usage.model ?? model), tokensIn: usage.tokensIn,
                       tokensOut: usage.output, searches: usage.searches, cost: priced?.cost, isEstimate: priced?.isEstimate ?? usage.isEstimate)
    }
}

/// A price the person typed for a model Inglenook doesn't know, in millionths of a dollar for a million tokens.
public struct TypedPrice: Codable, Sendable, Hashable {
    public var input: Int
    public var output: Int

    public init(input: Int, output: Int) {
        self.input = max(input, 0)
        self.output = max(output, 0)
    }

    /// Searches at what the provider's newer models charge.
    func price(_ model: String, kind: BrainKind) -> ModelPrice {
        let read = Double(input) / 1_000_000, wrote = Double(output) / 1_000_000
        return ModelPrice(kind: kind, model: ModelPrices.plainName(model), rates: TokenRates(read, cached: read, output: wrote),
                          searching: .each(kind == .gemini ? 0.014 : 0.01), isTyped: true)
    }
}
