import Foundation
import Testing
@testable import InglenookCore

/// The invented family in `Tests/Household` (29 Dec 2026): its statements, and its vault as older builds wrote it.
@Suite("The test household")
struct HouseholdTests {
    static let folder = RepositoryRulesTests.repo.appendingPathComponent("Tests/Household")
    /// Fields an old vault may lose on purpose, by the path to them, such as "app.oldSwitch".
    static let meantToGo: Set<String> = [
        // Home judges its own order now, and what was taken off or kept there stays chosen (30 Dec 2026).
        "homeLayout.order"
    ]

    // MARK: Money

    static func statement(_ name: String) throws -> Statement {
        let text = try String(contentsOf: folder.appendingPathComponent("Statements/\(name)"), encoding: .utf8)
        return try name.hasSuffix("txt") ? StatementReader.read(pdfText: text) : StatementReader.read(csv: text)
    }

    static func payments() throws -> [Payment] {
        let all = try ["Joint account November.csv", "Joint account December.csv", "Puffin card November.csv", "Puffin card December.txt"].map(statement)
        return all.flatMap { Payment.from(MoneyMonths.markingOwn($0, accounts: ["Joint account", "Puffin card"])) }
    }

    @Test func everyStatementAddsUp() throws {
        for name in ["Joint account November.csv", "Joint account December.csv", "Puffin card December.txt"] {
            #expect(StatementCheck.addsUp(try Self.statement(name)) == .addsUp, "\(name)")
        }
        #expect(try !Self.statement("Joint account December.csv").lines.contains { $0.description.contains("4111 1111") }, "A whole card number was kept")
    }

    @Test func eachMonthComesToWhatItShould() throws {
        let payments = try Self.payments()
        func month(_ number: Int) throws -> MonthBreakdown {
            MonthBreakdown.build(payments, month: MoneyMonth(try #require(StatementDay(year: 2026, month: number, day: 1))))
        }
        func pence(_ month: MonthBreakdown, _ category: MoneyCategory) -> Int { month.categories.first { $0.category == category }?.pence ?? 0 }
        let november = try month(11), december = try month(12)
        #expect(november.spent == 191_878 && december.spent == 202_427)
        #expect(november.moneyIn == 285_000 && december.moneyIn == 285_000)
        #expect(pence(november, .groceries) == 35_075 && pence(december, .groceries) == 40_625)
        #expect(pence(november, .household) == 122_900 && pence(december, .household) == 124_150)
        #expect(pence(november, .eatingOut) == 10_826 && pence(december, .eatingOut) == 5_795)
        #expect(december.rises.map(\.payee).sorted() == ["HEARTHSTONE ENERGY", "NETFLIX"])
        #expect(december.doubles.map(\.payee) == ["CLOTHING STORE"] && december.doubles.first?.pence == 4_800)
    }

    @Test func theMonthsPageAgrees() throws {
        var book = MoneyMonths.empty
        let names = ["Joint account", "Puffin card"]
        for (file, name) in [("Joint account November.csv", names[0]), ("Joint account December.csv", names[0]),
                             ("Puffin card November.csv", names[1]), ("Puffin card December.txt", names[1])] {
            try book.keep(Self.statement(file), as: name, beside: names)
        }
        #expect(book.accounts.count == 2)
        let december = MoneyMonth(try #require(StatementDay(year: 2026, month: 12, day: 1)))
        #expect(book.parts(in: december).reduce(0) { $0 + $1.pence(.groceries) } == 40_625)
        #expect(book.parts(in: december).reduce(0) { $0 + $1.pence(.household) } == 124_150)
    }

    // MARK: Vaults older builds wrote

    @Test func nothingInAnOlderVaultIsLost() throws {
        let saved = try FileManager.default.contentsOfDirectory(at: Self.folder.appendingPathComponent("Vaults"), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        for file in saved {
            let old = try Data(contentsOf: file)
            let vault = try JSONDecoder().decode(Vault.self, from: old)
            #expect(vault.unreadSections.isEmpty, "\(file.lastPathComponent): \(vault.unreadSections)")
            let lost = Self.lost(from: try JSONDecoder().decode(JSONValue.self, from: old),
                                 in: try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(vault)))
            #expect(lost.isEmpty, "\(file.lastPathComponent) lost \(lost.prefix(20).joined(separator: ", "))")
        }
    }

    /// The paths to anything in `old` that isn't in `new`, or isn't the same there. More in `new` is fine.
    static func lost(from old: JSONValue, in new: JSONValue?, at path: String = "") -> [String] {
        if meantToGo.contains(path) || old == .null { return [] }
        switch (old, new) {
        case let (.object(before), .object(after)?):
            return before.sorted { $0.key < $1.key }.flatMap { lost(from: $0.value, in: after[$0.key], at: path.isEmpty ? $0.key : "\(path).\($0.key)") }
        case let (.array(before), .array(after)?):
            guard before.count <= after.count else { return ["\(path) (\(before.count) became \(after.count))"] }
            // A set's order isn't kept, so each is looked for anywhere before it is called lost.
            return before.enumerated().flatMap { index, value in
                after.contains(value) || lost(from: value, in: after[index], at: path).isEmpty ? [] : lost(from: value, in: after[index], at: "\(path)[\(index)]")
            }
        default:
            return old == new ? [] : [path]
        }
    }

    @Test func whatIsLostIsNoticed() {
        let old = JSONValue.object(["people": .array([.object(["name": .string("Percy")]), .object(["name": .string("Sam")])]), "on": .bool(true)])
        #expect(Self.lost(from: old, in: old).isEmpty)
        #expect(Self.lost(from: old, in: .object(["people": .array([.object(["name": .string("Percy"), "age": .int(7)]), .object(["name": .string("Sam")])]),
                                                   "on": .bool(true), "new": .int(1)])).isEmpty)
        #expect(Self.lost(from: old, in: .object(["on": .bool(true)])) == ["people"])
        #expect(Self.lost(from: old, in: .object(["people": .array([.object(["name": .string("Percy")])]), "on": .bool(false)])) == ["on", "people (2 became 1)"])
    }

    /// It can only ever run in a simulator, only on an empty Inglenook, and only save the invented family.
    @Test func theHouseholdStaysOffPhones() throws {
        let source = try OutsideClearingSourceTests.source("Shared/Model/TestHousehold.swift")
        #expect(source.hasPrefix("#if DEBUG") && source.contains("#if targetEnvironment(simulator)"))
        #expect(source.contains("if TestHousehold.isEmpty(vault)") && source.contains("isSubset(of: vault.profiles.people"))
    }
}
