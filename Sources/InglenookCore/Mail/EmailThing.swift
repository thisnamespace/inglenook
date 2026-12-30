import Foundation

// What an email had in it (30 Dec 2026), one card for each: something for the calendar, something to do, a bill, a renewal,
// a payment made, a refund on its way. Each waits for the person's tap, and the tap opens the form that is there
// already, filled in (rule 4). In memory only, but across a lock, when the ones not yet dealt with go into the vault with
// Capture's other drafts (`KeptCapture`), without an amount if the money lock is on.

public struct EmailThing: Codable, Sendable, Equatable, Identifiable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case event, toDo, pay, renews, paid, refund

        /// Ones that open Bills and renewals.
        public var isBill: Bool { self == .pay || self == .renews }
    }

    public let id: UUID
    public let emailID: UUID
    public let kind: Kind
    public let title: String
    /// An event or something to do whose day could be read, as Capture's own card has it.
    public internal(set) var draft: CaptureDraft?
    /// The day, for anything else. Nil when the email gave none, or none that could be read.
    public let day: Date?
    /// Never below zero. Nil when no amount could be read.
    public internal(set) var pence: Int?
    /// An amount that isn't in pounds, as it was written.
    public internal(set) var written: String?
    public let period: BillingPeriod?
    public let dueKind: DueKind?
    /// Where, and what to wear and bring, for an event with no day.
    public internal(set) var details: DayDetails
    /// Who it is for, when that isn't someone in People.
    public let who: String?
    /// The words it was read from, without any amount.
    public let line: String

    init(id: UUID = UUID(), emailID: UUID, kind: Kind, title: String, draft: CaptureDraft? = nil, day: Date? = nil, pence: Int? = nil,
         written: String? = nil, period: BillingPeriod? = nil, dueKind: DueKind? = nil, details: DayDetails = .none, who: String? = nil, line: String) {
        self.id = id
        self.emailID = emailID
        self.kind = kind
        self.title = title
        self.draft = draft
        self.day = day
        self.pence = pence
        self.written = written
        self.period = period
        self.dueKind = dueKind
        self.details = details
        self.who = who
        self.line = line
    }

    /// A date found in an email's own words.
    public init(_ draft: CaptureDraft, in email: SavedEmail) {
        var draft = draft
        // The email it is under says who sent it.
        draft.sentBy = nil
        self.init(emailID: email.id, kind: draft.kind == .event ? .event : .toDo, title: draft.title, draft: draft, line: draft.line)
    }

    var soonest: Date { draft?.start ?? day ?? .distantFuture }

    // MARK: By email

    public struct Group: Identifiable, Sendable, Equatable {
        /// The email's.
        public let id: UUID
        /// Nil after a lock, which keeps no email.
        public let email: SavedEmail?
        public let things: [EmailThing]
    }

    /// By email, the one with the soonest thing first, and soonest first in each. Ones with no day come last.
    public static func groups(_ things: [EmailThing], emails: [SavedEmail]) -> [Group] {
        var order: [UUID] = []
        for thing in things where !order.contains(thing.emailID) { order.append(thing.emailID) }
        let groups = order.map { id -> Group in
            let mine = things.enumerated().filter { $0.element.emailID == id }
                .sorted { ($0.element.soonest, $0.offset) < ($1.element.soonest, $1.offset) }
            return Group(id: id, email: emails.first { $0.id == id }, things: mine.map(\.element))
        }
        return groups.enumerated().sorted { a, b in
            let first = a.element.things.first?.soonest ?? .distantFuture, second = b.element.things.first?.soonest ?? .distantFuture
            return (first, a.offset) < (second, b.offset)
        }.map(\.element)
    }

    /// Emails nothing was found in.
    public static func empty(_ emails: [SavedEmail], things: [EmailThing]) -> [SavedEmail] {
        let found = Set(things.map(\.emailID))
        return emails.filter { !found.contains($0.id) }
    }

    /// The one line on Home. Nil with nothing there.
    public static func homeLine(emails: Int, things: Int) -> String? {
        let sealed = emails == 1 ? "1 email" : "\(emails) emails", open = things == 1 ? "1 thing" : "\(things) things"
        switch (emails > 0, things > 0) {
        case (false, false): return nil
        case (false, true): return "\(open) from your emails"
        case (true, false): return emails == 1 ? "\(sealed) with something in it" : "\(sealed) with something in them"
        case (true, true): return "\(sealed) and \(open) to look through"
        }
    }

    // MARK: Money

    /// "£84.20", or as it was written in another currency.
    public var amountText: String? { pence.map(MoneyText.pounds) ?? written }

    /// How often it is paid: said, or plain from what it is.
    private var paidEvery: BillingPeriod? { period ?? (dueKind == .insurance || dueKind == .mot ? .yearly : nil) }

    /// For Bills, which keeps an amount only with how often it is paid. A one-off's is never guessed at.
    public var price: Price? {
        guard kind.isBill, let pence, let paidEvery else { return nil }
        return Price(pence: pence, period: paidEvery)
    }

    /// Said in the form when the email gave an amount that Bills can't take as it is.
    public var amountNote: String? {
        guard kind.isBill, price == nil, let amountText else { return nil }
        return "The email says \(amountText). Type it here only if it's paid again and again, and choose how often. A bill with a price repeats."
    }

    /// For a change to a bill whose price is locked away: the price there stays as it is.
    public var withoutAmount: EmailThing {
        var thing = self
        thing.pence = nil
        thing.written = nil
        return thing
    }

    /// As a payment as you spend. Nil with no amount. It has this one's id, so it can't go in twice.
    public func payment(now: Date, calendar: Calendar) -> SpentPayment? {
        guard kind == .paid, amountText != nil else { return nil }
        let day = StatementDay(day ?? now, calendar: calendar)
        return SpentPayment(id: id, at: now, day: day, place: SpentPayment.tidy(title), pence: -(pence ?? 0), written: pence == nil ? written : nil, byHand: true)
    }

    // MARK: Forms

    /// For the reminder form.
    public var reminder: (title: String, due: Date?, hasTime: Bool) {
        guard let draft else { return (title, day, false) }
        return (draft.reminderTitle, draft.start, !draft.isAllDay)
    }

    /// For the event form when no day could be read. The day in it is only where the form starts.
    public func undatedEvent(now: Date, calendar: Calendar) -> EventDraft {
        let start = QuickEntry.nextHour(after: now, calendar: calendar)
        let notes = EventLines.adding(details, readFrom: TimeSource.shared(on: now, calendar: calendar), to: nil, start: start, isAllDay: false, calendar: calendar)
        return EventDraft(title: title, start: start, end: start.addingTimeInterval(3600), location: details.place ?? "", notes: notes)
    }

    // MARK: Across a lock

    /// What may be kept in the vault. A payment never is, and with the money lock on no amount is.
    func kept(withAmounts: Bool) -> EmailThing? {
        guard kind != .paid, !SecurityCodes.isSecurityLine(line), !SecurityCodes.isSecurityLine(title) else { return nil }
        var thing = withAmounts ? self : withoutAmount
        thing.draft?.sentBy = nil
        return thing
    }
}

/// A bill or renewal that is there already, and whether the email says anything else about it.
public struct EmailBillMatch: Sendable, Equatable {
    public let item: DueItem
    public let sameDay: Bool
    public let samePrice: Bool

    public var isSettled: Bool { sameDay && samePrice }

    private static let general: Set<String> = [
        "the", "your", "our", "and", "for", "bill", "bills", "payment", "renewal", "renews", "subscription", "membership", "trial", "free", "plan",
        "monthly", "annual", "yearly", "premium", "account", "ltd", "limited", "plc"
    ]

    private static func words(_ title: String) -> Set<String> {
        let all = Set(ProfileText.folded(title).split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 1 })
        let telling = all.subtracting(general)
        return telling.isEmpty ? all : telling
    }

    /// The open one this is about: the same words in its name, the same kind first and then the nearest day.
    /// - Parameter showsPrices: false while money is locked, when nothing is said about a price.
    public static func find(_ thing: EmailThing, in items: [DueItem], showsPrices: Bool, calendar: Calendar) -> EmailBillMatch? {
        guard thing.kind.isBill else { return nil }
        let wanted = words(thing.title)
        guard !wanted.isEmpty else { return nil }
        let alike = Bills.only(items).filter { item in
            let theirs = words(item.title)
            return !theirs.isEmpty && (theirs.isSubset(of: wanted) || wanted.isSubset(of: theirs))
        }
        func rank(_ item: DueItem) -> (Int, TimeInterval) {
            let away = item.due.flatMap { due in thing.day.map { abs(due.timeIntervalSince($0)) } } ?? .greatestFiniteMagnitude
            return (item.kind == thing.dueKind ? 0 : 1, away)
        }
        guard let item = alike.min(by: { rank($0) < rank($1) }) else { return nil }
        let sameDay = thing.day.map { day in item.due.map { calendar.isDate($0, inSameDayAs: day) } ?? false } ?? true
        let samePrice = !showsPrices || thing.pence == nil || item.extras.price?.pence == thing.pence
        return EmailBillMatch(item: item, sameDay: sameDay, samePrice: samePrice)
    }

    /// "Already in Bills: Netflix, Friday 8 January, in 9 days, £9.99 a month."
    public func alreadyLine(showsPrices: Bool, now: Date, calendar: Calendar) -> String {
        let price = showsPrices ? item.extras.price?.text : nil
        let parts = [item.title, item.due.map { Bills.when($0, now: now, calendar: calendar) }, price].compactMap { $0 }
        return "Already in Bills: \(parts.joined(separator: ", "))."
    }

    /// "This email says Tuesday 12 January, £12.99." Nil when they agree.
    public func differenceLine(_ thing: EmailThing, now: Date, calendar: Calendar) -> String? {
        let day = sameDay ? nil : thing.day.map { Bills.when($0, now: now, calendar: calendar) }
        let parts = [day, samePrice ? nil : thing.amountText].compactMap { $0 }
        return parts.isEmpty ? nil : "This email says \(parts.joined(separator: ", "))."
    }
}
