import Foundation

// The limits on what a key spends, and what happens at one (Michael, 30 Dec 2026: "take that divided by days
// in the month and then say you have exceeded daily quota, do you want to go over, at this rate will run out by
// x"). All plain code. An answer under way is never cut off: a limit is looked at before something goes.

/// A limit on one question or one conversation.
public enum CostCap: Sendable, Hashable, Codable {
    /// Worked out from the month's amount.
    case fromTheMonth
    case off
    /// Millionths of a dollar.
    case amount(Int)

    public init(from decoder: Decoder) throws {
        let kept = try decoder.singleValueContainer().decode(String.self)
        if kept == "off" { self = .off } else if let amount = Int(kept) { self = .amount(max(amount, 0)) } else { self = .fromTheMonth }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .fromTheMonth: try container.encode("month")
        case .off: try container.encode("off")
        case .amount(let amount): try container.encode(String(amount))
        }
    }
}

/// The limits for one key.
public struct CostLimits: Codable, Sendable, Hashable {
    /// What a month may cost, in millionths of a dollar. Nil until set: then web search keeps the count it had.
    public var month: Int?
    /// The day of the month it starts on, since credits may renew on another day than the first.
    public var startDay: Int
    public var question: CostCap
    public var conversation: CostCap

    /// The amounts offered, in dollars.
    public static let offered = [20, 50, 100]
    /// The most that can be typed, in dollars.
    public static let most = 10_000

    public init(month: Int? = nil, startDay: Int = 1, question: CostCap = .fromTheMonth, conversation: CostCap = .fromTheMonth) {
        self.month = month.flatMap { $0 > 0 ? $0 : nil }
        self.startDay = min(max(startDay, 1), 31)
        self.question = question
        self.conversation = conversation
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(month: try c.decodeIfPresent(Int.self, forKey: .month), startDay: try c.decodeIfPresent(Int.self, forKey: .startDay) ?? 1,
                  question: try c.decodeIfPresent(CostCap.self, forKey: .question) ?? .fromTheMonth,
                  conversation: try c.decodeIfPresent(CostCap.self, forKey: .conversation) ?? .fromTheMonth)
    }

    /// What one question may cost before it is mentioned: about a twelfth of an ordinary day. $0.25 of $100.
    public var questionLimit: Int? { limit(question, from: { $0 / 360 }, least: 20_000) }

    /// The same for a conversation: about half a day. $1.50 of $100.
    public var conversationLimit: Int? { limit(conversation, from: { $0 / 60 }, least: 100_000) }

    private func limit(_ cap: CostCap, from share: (Int) -> Int, least: Int) -> Int? {
        switch cap {
        case .off: nil
        case .amount(let amount): amount
        case .fromTheMonth: month.map { max(Self.round(share($0)), least) }
        }
    }

    /// Down to a figure a person would choose: 1, 1.5, 2, 2.5, 3, 4, 5 or 7.5, and the same in tens and tenths.
    static func round(_ amount: Int) -> Int {
        var unit = 1
        while amount >= unit * 100 { unit *= 10 }
        // `amount` is now between 10 and 99 of these units, or small enough not to matter.
        let nice = [75, 50, 40, 30, 25, 20, 15, 10].first { amount >= $0 * unit }
        return nice.map { $0 * unit } ?? amount
    }

    /// What was typed, such as "$75", "75" or "7.50", in millionths of a dollar. Nil when it isn't an amount
    /// anyone would set.
    public static func amount(typed: String, most: Int = CostLimits.most) -> Int? {
        let plain = typed.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "$", with: "").replacingOccurrences(of: ",", with: "")
        guard plain.range(of: #"^\d{0,6}(\.\d{0,6})?$"#, options: .regularExpression) != nil, let dollars = Double(plain.hasPrefix(".") ? "0" + plain : plain),
              dollars > 0, dollars <= Double(most) else { return nil }
        return Int((dollars * 1_000_000).rounded())
    }
}

/// When the month's amount will be used up, if things go on as they are.
public enum CostForecast: Sendable, Equatable {
    /// Too few days to say.
    case notYet
    case runsOut(CostDay)
    /// The month ends first.
    case lasts

    /// The fewest days of use it needs, today among them.
    static let fewestDays = 3
}

/// Where one key stands now.
public struct CostStanding: Sendable, Equatable {
    public var month: CostMonth
    public var today: CostDay
    /// The month's amount, or nil when none is set.
    public var amount: Int?
    public var spent: CostSum
    public var spentToday: CostSum
    /// What was left at the start of today, divided by the days left with today among them. It is worked out
    /// from the days before, so it doesn't move while someone is using it: a quiet day leaves a little more for
    /// each after it, and a busy one a little less.
    public var share: Int?
    public var forecast: CostForecast

    public var isMonthUsed: Bool { amount.map { spent.cost >= $0 } ?? false }
    public var isShareUsed: Bool { share.map { spentToday.cost >= $0 } ?? false }
}

extension CostBook {
    public func standing(_ kind: BrainKind, now: Date, calendar: Calendar) -> CostStanding {
        let limits = self.limits(for: kind), today = CostDay(now, calendar: calendar)
        let month = CostMonth(holding: today, startDay: limits.startDay)
        let before = sum(kind, from: month.first, before: today), spentToday = sum(kind, from: today, before: today.adding(1))
        let share = limits.month.map { max($0 - before.cost, 0) / month.left(from: today) }
        return CostStanding(month: month, today: today, amount: limits.month, spent: before + spentToday, spentToday: spentToday, share: share,
                            forecast: forecast(kind, amount: limits.month, spent: before.cost + spentToday.cost, month: month, today: today))
    }

    /// By the average of the seven days before today. Today counts too once it has cost more than that, since by
    /// then it is part of how things are going.
    private func forecast(_ kind: BrainKind, amount: Int?, spent: Int, month: CostMonth, today: CostDay) -> CostForecast {
        guard let amount, let first = firstDay(kind), first.days(to: today) + 1 >= CostForecast.fewestDays else { return .notYet }
        let from = max(first, today.adding(-7)), days = from.days(to: today)
        let earlier = sum(kind, from: from, before: today).cost, now = sum(kind, from: today, before: today.adding(1)).cost
        let average = Double(earlier) / Double(days)
        let rate = Double(now) > average ? Double(earlier + now) / Double(days + 1) : average
        guard spent < amount else { return .runsOut(today) }
        guard rate > 0 else { return .lasts }
        // Whole days after today that what is left will pay for.
        let lasting = Double(amount - spent) / rate
        guard lasting < Double(today.days(to: month.next)) else { return .lasts }
        let out = today.adding(max(Int(lasting.rounded(.up)), 1))
        return out < month.next ? .runsOut(out) : .lasts
    }

    // MARK: Carrying on

    /// Carry on for today: today's share isn't asked about again for this key until tomorrow.
    public mutating func carryOn(_ kind: BrainKind, now: Date, calendar: Calendar) {
        carriedOn[kind.rawValue] = CostDay(now, calendar: calendar).key
    }

    public func hasCarriedOn(_ kind: BrainKind, now: Date, calendar: Calendar) -> Bool {
        carriedOn[kind.rawValue] == CostDay(now, calendar: calendar).key
    }

    /// Shows the quiet line at most once a day: true the first time today that most of the share is used.
    public mutating func warnOnce(_ kind: BrainKind, now: Date, calendar: Calendar) -> Bool {
        let standing = self.standing(kind, now: now, calendar: calendar)
        guard let share = standing.share, share > 0, !standing.isShareUsed, !standing.isMonthUsed,
              standing.spentToday.cost * 100 >= share * 80, warned[kind.rawValue] != standing.today.key else { return false }
        warned[kind.rawValue] = standing.today.key
        return true
    }
}

// MARK: Who may go over

/// Whether someone who isn't the key's owner may go past their share. A person's own key goes to nobody else, only to
/// their own approved devices. The family's has one limit for everyone and no parts (`FamilyKeyHere`).
public enum GoingOver: String, Codable, Sendable, CaseIterable {
    case yes, askMe, no
}

/// Who is asking.
public enum CostAsker: Sendable, Equatable {
    /// The person whose key it is: may always go over, and change the limits.
    case owner
    /// Another adult, with their part of the month's amount in hundredths, and what its owner allows.
    case adult(part: Int, goingOver: GoingOver)
    /// Never past a limit, and never told of money.
    case child
}

extension Vault {
    /// Who uses the keys on this device: whoever "This is me" says, and a child is one by their profile.
    public var costAsker: CostAsker { profiles.ownerProfile?.stage == .child ? .child : .owner }
}

// MARK: At a limit

/// Why something waits before it goes.
public enum CostStop: Sendable, Equatable {
    /// The month's amount is used.
    case month(amount: Int, next: CostDay)
    /// The same for the family's key, across every phone. `isMine`: this person added it. `hasOwn`: they have a key of
    /// their own for this company, to use in its place if they say so.
    case familyMonth(amount: Int, next: CostDay, isMine: Bool, hasOwn: Bool)
    /// Today's share is used.
    case today(share: Int, amount: Int, forecast: CostForecast)
    /// The conversation has cost more than its limit.
    case conversation(used: Int)
    /// One thing that will probably cost more than a question may.
    case costly(least: Int, most: Int)
    /// There is a limit, and nobody knows what this model costs.
    case noPrice(model: String)
}

public enum CostChoice: String, Sendable, CaseIterable {
    /// Ask this one, and ask again next time.
    case once
    case forToday
    /// Raise the month's amount, in Settings.
    case raise
    /// Type the model's price, in Settings.
    case givePrice
    case newConversation
    /// Go on with this conversation.
    case thisConversation
    case onDevice
    /// Ask the adult whose key it is.
    case askOwner
    /// This person's own key, in place of the family's, until the family's month starts again.
    case ownKey
    case notNow
}

/// What is about to be sent.
public struct CostJob: Sendable {
    public var kind: BrainKind
    public var model: String
    public var guess: CostEstimate.Guess
    /// What the conversation it belongs to has cost, and how much of that has been agreed to.
    public var conversation: Int
    public var conversationAgreed: Int
    /// Nobody tapped for it: a skill whose time came, or the weekly price check. It never goes past a limit.
    public var byItself: Bool

    public init(_ settings: BrainSettings, guess: CostEstimate.Guess, conversation: Int = 0, conversationAgreed: Int = 0, byItself: Bool = false) {
        kind = settings.kind
        model = settings.model
        self.guess = guess
        self.conversation = conversation
        self.conversationAgreed = conversationAgreed
        self.byItself = byItself
    }
}

public enum CostGate {
    /// What stops this from going, or nil when nothing does. The month's amount comes before today's share, and
    /// a limit on the whole before a limit on one conversation or question.
    /// - Parameter elsewhere: spent this month and not in the book, for the family's key.
    /// - Parameter daily: whether the month is shared out over its days. The family's key has only the month.
    public static func stop(_ job: CostJob, book: CostBook, asker: CostAsker = .owner, elsewhere: Int = 0, daily: Bool = true,
                            now: Date, calendar: Calendar) -> CostStop? {
        guard job.kind.usesYourKey else { return nil }
        let limits = book.limits(for: job.kind)
        let standing = book.standing(job.kind, now: now, calendar: calendar)
        let price = book.price(job.model, kind: job.kind, on: standing.today)
        let guess = price.map(job.guess.cost)
        let carriesOn = !job.byItself && asker == .owner && book.hasCarriedOn(job.kind, now: now, calendar: calendar)
        if let whole = standing.amount, let day = standing.share {
            // Another adult has their part of both.
            var part = 100
            if case .adult(let given, _) = asker { part = min(max(given, 0), 100) }
            let amount = whole * part / 100, share = day * part / 100
            // What nobody asked for has to fit in what is left, and not only start before it runs out.
            let ahead = job.byItself ? guess?.upperBound ?? 0 : 0
            if standing.spent.cost + elsewhere + ahead >= amount { return .month(amount: amount, next: standing.month.next) }
            if daily, !carriesOn, standing.spentToday.cost + ahead >= share { return .today(share: share, amount: amount, forecast: standing.forecast) }
            if price == nil, !carriesOn { return .noPrice(model: job.model) }
        }
        if let limit = limits.conversationLimit, job.conversation >= max(limit, job.conversationAgreed), job.conversation > 0 {
            return .conversation(used: job.conversation)
        }
        // Probably: the middle of the guess is past it.
        if let limit = limits.questionLimit, let guess, (guess.lowerBound + guess.upperBound) / 2 > limit {
            return .costly(least: guess.lowerBound, most: guess.upperBound)
        }
        return nil
    }

    /// The ways on from a stop, best first.
    /// - Parameter onDevice: Apple's model can answer this on the device.
    public static func choices(_ stop: CostStop, asker: CostAsker = .owner, onDevice: Bool) -> [CostChoice] {
        let device: [CostChoice] = onDevice ? [.onDevice] : []
        if case .conversation = stop {
            return asker == .child ? [.newConversation] + device + [.notNow] : [.newConversation, .thisConversation]
        }
        switch asker {
        case .child, .adult(_, .no): return device + [.notNow]
        case .adult(_, .askMe): return [.askOwner] + device + [.notNow]
        case .adult(_, .yes): return [.once] + device + [.notNow]
        case .owner: break
        }
        switch stop {
        case .month: return [.raise, .once] + device + [.notNow]
        case .familyMonth(_, _, let isMine, let hasOwn):
            // Going over is for whoever's money it is. Anyone else has their own key, if they have one.
            let own: [CostChoice] = hasOwn ? [.ownKey] : []
            return (isMine ? [.raise] + own + [.once] : own) + device + [.notNow]
        case .today: return [.once, .forToday] + device + [.notNow]
        case .costly: return [.once] + device + [.notNow]
        case .noPrice: return [.givePrice, .once, .forToday] + device + [.notNow]
        case .conversation: return [.newConversation, .thisConversation]
        }
    }

    /// After Carry on, a conversation isn't asked about again until it has cost as much again.
    public static func agreed(after used: Int) -> Int { used * 2 }

    /// Every word an answer to a stop is made of.
    private static let answering = Set(("no nope nah not don't never stop cancel leave it now thanks thank you use the ai on this my phone device instead "
        + "start a new one again afresh conversation just only yes yeah yep ok okay sure please carry go ahead do keep going for today then and that's fine own key mine").split(separator: " ").map(String.init))

    /// What someone said to a stop read out to them, or nil when it is no answer. A no anywhere wins, and
    /// nothing goes on anything less than a plain yes.
    public static func choice(said: String, to stop: CostStop, choices: [CostChoice]) -> CostChoice? {
        let words = said.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").split { !$0.isLetter && $0 != "'" }.map(String.init)
        let text = " " + words.joined(separator: " ") + " "
        // Any other word makes it another question: "please add milk" isn't a yes.
        guard !words.isEmpty, words.allSatisfy(answering.contains) else { return nil }
        func offers(_ choice: CostChoice) -> CostChoice? { choices.contains(choice) ? choice : nil }
        let no: Set<String> = ["no", "nope", "nah", "not", "don't", "never", "stop", "cancel", "leave"]
        if words.contains(where: no.contains) { return .notNow }
        if [" on this phone ", " on my phone ", " on the phone ", " on this device ", " on device "].contains(where: text.contains) { return offers(.onDevice) }
        // Only when it is asked for by name: it is their own money.
        if [" own key ", " my key "].contains(where: text.contains) { return offers(.ownKey) }
        if [" new one ", " start again ", " start afresh ", " new conversation "].contains(where: text.contains) { return offers(.newConversation) }
        if [" just this one ", " only this one ", " this one "].contains(where: text.contains) { return offers(.once) }
        let yes = [" yes ", " yeah ", " yep ", " ok ", " okay ", " sure ", " please ", " carry on ", " go on ", " go ahead ", " do it ", " keep going ", " for today "]
        guard yes.contains(where: text.contains) else { return nil }
        // Carrying on by voice means carrying on, and not being asked before every question.
        return offers(.forToday) ?? offers(.thisConversation) ?? offers(.once)
    }
}
