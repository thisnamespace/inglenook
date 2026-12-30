import Foundation
import Testing
@testable import InglenookCore

struct MoneyLockTests {
    private static let price = Price(pence: 1099, period: .monthly)
    private static let before = Price(pence: 999, period: .monthly)

    private static func lock() throws -> MoneyLock {
        let key = StoreLock.newKey()
        return MoneyLock(lock: try StoreLock(key, store: .money, kind: .pin, secret: "482915", deviceSecret: StoreLock.newKey(), rounds: 10),
                         recovery: try StoreRecovery(key, store: .money, code: RecoveryCode()), biometrics: false)
    }

    /// The code is shown once, so until someone says it is kept, Money lock offers a new one. A lock made before
    /// this was asked opens, and hasn't been told.
    @Test func aRecoveryCodeIsKeptOnlyOnceSomeoneSaysSo() throws {
        var lock = try Self.lock()
        #expect(!lock.hasKeptCode)
        let older = String(decoding: try JSONEncoder().encode(lock), as: UTF8.self)
        #expect(!older.contains("codeKept"))
        let opened = try JSONDecoder().decode(MoneyLock.self, from: Data(older.utf8))
        #expect(!opened.hasKeptCode)
        lock.codeKept = true
        let back = try JSONDecoder().decode(MoneyLock.self, from: try JSONEncoder().encode(lock))
        #expect(back.hasKeptCode)
    }

    @Test func amountsLeaveTheVaultAndComeBackOnlyWhileOpen() throws {
        let notes = ["a": DueExtras(kind: .subscription, price: Self.price, was: Self.before), "b": DueExtras(kind: .mot, leadDays: 20)]
        var store = MoneyStore()
        let bare = store.absorb(notes)
        #expect(bare.values.allSatisfy { $0.price == nil && $0.was == nil })
        let kept = String(decoding: try JSONEncoder().encode(bare), as: UTF8.self)
        // As a value and not anywhere: the note's random identifier can hold "999" itself.
        #expect(!kept.contains(":1099") && !kept.contains(":999") && !kept.contains("\"pence\""))
        let shown = store.showing(bare)
        #expect(shown["a"]?.price == Self.price && shown["a"]?.was == Self.before)
        #expect(shown["b"]?.leadDays == 20 && bare["b"]?.amountsID == nil)
        #expect(MoneyStore.hiding(notes).values.allSatisfy { $0.price == nil && $0.was == nil })
    }

    @Test func aNoteMovedToAnotherKeyKeepsItsPrice() {
        var store = MoneyStore()
        let bare = store.absorb(["old": DueExtras(kind: .bill, price: Self.price)])
        // Undo of a delete brings the reminder back under a new identifier.
        let moved = ["new": bare["old"]!]
        let again = store.absorb(moved)
        #expect(store.showing(again)["new"]?.price == Self.price)
    }

    @Test func savingWhileOpenReplacesOrClearsThePrice() throws {
        var store = MoneyStore()
        let bare = store.absorb(["a": DueExtras(kind: .bill, price: Self.price)])
        var note = try #require(store.showing(bare)["a"])
        note.price = Price(pence: 1299, period: .monthly)
        let dearer = store.take(note)
        #expect(dearer.price == nil && dearer.amountsID == bare["a"]?.amountsID)
        #expect(store.showing(["a": dearer])["a"]?.price?.pence == 1299)
        note.price = nil
        let cleared = store.take(note)
        #expect(cleared.amountsID == nil && store.bills.isEmpty)
    }

    @Test func openingTakesInWhatWaitedAndDropsWhatWentAMonthAgo() {
        var store = MoneyStore()
        let bare = store.absorb(["a": DueExtras(kind: .bill, price: Self.price), "b": DueExtras(kind: .bill, price: Self.before)])
        // While it was locked, b was deleted and c was added with a price.
        let start = Date()
        let next = store.absorb(["a": bare["a"]!, "c": DueExtras(kind: .bill, price: Price(pence: 500, period: .weekly))], now: start)
        // b's note could still come back, from Undo or a copy, so its price waits a month.
        #expect(store.bills.count == 3)
        var undone = store
        let back = undone.absorb(next.merging(["b": bare["b"]!]) { $1 }, now: start.addingTimeInterval(86_400))
        #expect(undone.showing(back)["b"]?.price == Self.before)
        _ = store.absorb(next, now: start.addingTimeInterval(MoneyStore.keepsUnused - 60))
        #expect(store.bills.count == 3)
        _ = store.absorb(next, now: start.addingTimeInterval(MoneyStore.keepsUnused))
        #expect(store.bills.count == 2)
        #expect(next.values.allSatisfy { $0.price == nil })
        #expect(store.showing(next)["a"]?.price == Self.price && store.showing(next)["c"]?.price?.pence == 500)
    }

    @Test func aLockMadeBeforeItCouldBeSetAsideStillReads() throws {
        var lock = try Self.lock()
        #expect(!String(decoding: try JSONEncoder().encode(lock), as: UTF8.self).contains("setAside"))
        lock.setAside = true
        #expect(try JSONDecoder().decode(MoneyLock.self, from: JSONEncoder().encode(lock)).setAside == true)
    }

    @Test func theLockIsKeptButNeverTravels() throws {
        var vault = Vault()
        vault.moneyLock = try Self.lock()
        let read = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(read.moneyLock == vault.moneyLock)
        #expect(vault.forAnotherDevice().moneyLock == nil)
        // A copy restored here doesn't switch it off.
        #expect(vault.restoring(Vault()).moneyLock == vault.moneyLock)
        let plain = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(Vault()))
        #expect(plain.moneyLock == nil)
    }
}
