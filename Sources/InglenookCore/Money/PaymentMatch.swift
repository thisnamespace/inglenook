import Foundation

// Counting each payment once across statements, and checking a statement against the bills the
// family entered. Plain code on what was read in this sitting: nothing is kept and no brain sees it.

/// Payments from several statements, counted once.
public enum PaymentDedupe {
    /// Two statements of the same account that overlap in time carry the same lines twice. Each
    /// payment is counted once: where both statements have a payment alike in day, payee and
    /// amount, the one with more of them is kept, since two coffees on one day are two payments.
    ///
    /// Statements are only treated as the same account when, over the days both cover, most of
    /// each side's lines are on the other too, with the same balance. Two people each paying £5 at the same shop
    /// on the same day, on different accounts, stay as two payments.
    public static func merge(_ payments: [Payment]) -> [Payment] {
        let byStatement = Dictionary(grouping: payments.enumerated(), by: { statementOf($0.element) })
        let statements = byStatement.keys.compactMap { $0 }.sorted { $0.value < $1.value }
        var dropped = Set<Int>()

        for (index, first) in statements.enumerated() {
            for second in statements.dropFirst(index + 1) where sameAccount(byStatement[first] ?? [], byStatement[second] ?? []) {
                let left = (byStatement[first] ?? []).filter { !dropped.contains($0.offset) }
                let right = (byStatement[second] ?? []).filter { !dropped.contains($0.offset) }
                let leftKeys = Dictionary(grouping: left, by: { $0.element.key })
                let rightKeys = Dictionary(grouping: right, by: { $0.element.key })
                for (key, theirs) in rightKeys {
                    guard let ours = leftKeys[key] else { continue }
                    // Keep the side with more; drop the other side's copies.
                    let drop = ours.count >= theirs.count ? theirs : ours
                    dropped.formUnion(drop.map(\.offset))
                }
            }
        }
        return payments.enumerated().filter { !dropped.contains($0.offset) }.map(\.element)
            .sorted { $0.day < $1.day }
    }

    private static func statementOf(_ payment: Payment) -> StatementFingerprint? {
        if case let .statement(fingerprint, _) = payment.origin { return fingerprint }
        return nil
    }

    /// Over the days both cover, more than half of each side's lines are on the other, and where
    /// both give a balance after a line, the balances agree.
    static func sameAccount(_ left: [(offset: Int, element: Payment)], _ right: [(offset: Int, element: Payment)]) -> Bool {
        guard let leftFirst = left.map(\.element.day).min(), let leftLast = left.map(\.element.day).max(),
              let rightFirst = right.map(\.element.day).min(), let rightLast = right.map(\.element.day).max() else { return false }
        let start = max(leftFirst, rightFirst), end = min(leftLast, rightLast)
        guard start <= end else { return false }
        let inLeft = left.map(\.element).filter { (start...end).contains($0.day) }
        let inRight = right.map(\.element).filter { (start...end).contains($0.day) }
        // By key first: years of statements would take too long line against line.
        func mostlyOn(_ lines: [Payment], _ others: [Payment]) -> Bool {
            let byKey = Dictionary(grouping: others, by: \.key)
            return !lines.isEmpty && lines.filter { line in
                byKey[line.key]?.contains { line.balance == nil || $0.balance == nil || line.balance == $0.balance } == true
            }.count * 2 > lines.count
        }
        return mostlyOn(inLeft, inRight) && mostlyOn(inRight, inLeft)
    }
}

/// One bill found on the statement.
public struct PaymentMatched: Sendable, Hashable, Identifiable {
    public let expected: Payment
    public let found: Payment
    public var id: String { expected.id }
}

/// A bill and a line that may be the same payment, for the person to say.
public struct PaymentUnsure: Sendable, Hashable, Identifiable {
    public enum Reason: Sendable, Hashable {
        /// The payee and day agree, the amount doesn't: the price may have changed.
        case amountDiffers
        /// The amount and day agree, and it is a Direct Debit or standing order, but under another name.
        case payeeDiffers
    }

    public let expected: Payment
    public let found: Payment
    public let reason: Reason
    public var id: String { expected.id }

    public var text: String {
        switch reason {
        case .amountDiffers: "The amount isn't the price in Bills. Check whether it has changed."
        case .payeeDiffers: "The amount and day fit, under another name. Check whether it is the same."
        }
    }
}

/// What a statement says about the bills the family entered.
public struct PaymentReconciliation: Sendable, Hashable {
    public var matched: [PaymentMatched] = []
    public var unsure: [PaymentUnsure] = []
    /// Bills expected in the statement's days that weren't on it.
    public var neverAppeared: [Payment] = []
    /// Direct Debits and standing orders on the statement that aren't in Bills: ones the family
    /// may want to add, by hand, with their own price.
    public var addedFromStatement: [Payment] = []
}

public enum PaymentMatch {
    /// How far either side of the due day a payment may be taken: weekends and bank holidays
    /// move a Direct Debit by a few days.
    public static let leeway = 4

    /// The payments the family's bills and subscriptions expect between two days, the statement's
    /// first and last, from each one's due date, price and how often it is paid. One with no price
    /// or no date expects nothing, and a trial expects nothing until it is a subscription.
    public static func expected(from items: [DueItem], from first: StatementDay, to last: StatementDay,
                                calendar: Calendar) -> [Payment] {
        items.flatMap { item -> [Payment] in
            guard [.bill, .subscription].contains(item.kind), let price = item.extras.price, let due = item.due else { return [] }
            let anchor = StatementDay(due, calendar: calendar)
            let payee = item.extras.onStatement ?? item.extras.service.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } ?? item.title
            return occurrences(of: anchor, every: price.period, from: first, to: last)
                .map { Payment(origin: .bill(item.id), day: $0, payee: payee, pence: -price.pence, kind: .other) }
        }
        .sorted { $0.day < $1.day }
    }

    /// Each day it falls on between two days, stepping from the anchor either way.
    static func occurrences(of anchor: StatementDay, every period: BillingPeriod, from start: StatementDay, to end: StatementDay) -> [StatementDay] {
        func step(_ count: Int) -> StatementDay {
            switch period {
            case .weekly: anchor.adding(days: 7 * count)
            case .monthly: anchor.adding(months: count)
            case .quarterly: anchor.adding(months: 3 * count)
            case .yearly: anchor.adding(months: 12 * count)
            }
        }
        var days: [StatementDay] = []
        var count = 0
        while step(count) > start { count -= 1 }
        while step(count) <= end, days.count < 400 {
            if step(count) >= start { days.append(step(count)) }
            count += 1
        }
        return days
    }

    /// Each expected payment matched to a line money left by, once each. A line can only match one
    /// bill. Same payee, same amount and within `leeway` days is a match; one of those three off,
    /// as `PaymentUnsure` says, is for the person to decide; anything further is not the same.
    public static func reconcile(expected: [Payment], found: [Payment]) -> PaymentReconciliation {
        var result = PaymentReconciliation()
        var used = Set<String>()
        let out = found.filter { $0.pence < 0 && $0.kind != .transfer }
        func near(_ bill: Payment) -> [Payment] {
            out.filter { !used.contains($0.id) && abs(bill.day.days(to: $0.day)) <= leeway }
                .sorted { abs(bill.day.days(to: $0.day)) < abs(bill.day.days(to: $1.day)) }
        }

        var waiting: [Payment] = []
        // Sure matches first, so a near miss never takes a line a sure one needed.
        for bill in expected {
            if let line = near(bill).first(where: { samePayee(bill, $0) && $0.pence == bill.pence }) {
                used.insert(line.id)
                result.matched.append(PaymentMatched(expected: bill, found: line))
            } else {
                waiting.append(bill)
            }
        }
        for bill in waiting {
            let lines = near(bill)
            if let line = lines.first(where: { samePayee(bill, $0) }) {
                used.insert(line.id)
                result.unsure.append(PaymentUnsure(expected: bill, found: line, reason: .amountDiffers))
            } else if let line = lines.first(where: { $0.pence == bill.pence && [.directDebit, .standingOrder].contains($0.kind) }) {
                used.insert(line.id)
                result.unsure.append(PaymentUnsure(expected: bill, found: line, reason: .payeeDiffers))
            } else {
                result.neverAppeared.append(bill)
            }
        }
        result.addedFromStatement = out.filter { line in
            !used.contains(line.id) && [.directDebit, .standingOrder].contains(line.kind)
                && !expected.contains { samePayee($0, line) }
        }
        return result
    }

    /// The payees share a word of three letters or more, once the words that say how it was paid
    /// are taken out: "Council tax" and "NORTHTOWN COUNCIL" do, "Streamly" and "STREAMLY.COM" do.
    static func samePayee(_ left: Payment, _ right: Payment) -> Bool { sharesAName(left.payee, right.payee) }

    static func sharesAName(_ left: String, _ right: String) -> Bool {
        let ours = Set(PaymentKey.payee(left).split(separator: " ").filter { $0.count >= 3 })
        let theirs = Set(PaymentKey.payee(right).split(separator: " ").filter { $0.count >= 3 })
        return !ours.isDisjoint(with: theirs)
    }
}
