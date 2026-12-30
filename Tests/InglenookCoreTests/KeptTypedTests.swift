import Foundation
import Testing
@testable import InglenookCore

/// Every form keeps what was typed across a lock (Michael's decision, 30 Dec 2026). The names are invented.
@Suite struct KeptTypedTests {
    private struct Boxes: Codable, Equatable {
        var name: String
        var note = ""
        var day = Date(timeIntervalSince1970: 1_798_000_000)
        var people: Set<UUID> = []
    }

    private static let saved = Date(timeIntervalSince1970: 1_798_000_000)

    @Test func theBoxesComeBackAsTheyWere() throws {
        let boxes = Boxes(name: "Water filter", note: "The blue one", people: [UUID()])
        let kept = try #require(KeptTyped(.replace, id: "abc", title: boxes.name, fields: boxes))
        var vault = Vault()
        vault.keptPlace = KeptPlace(savedAt: Self.saved, form: .typed(kept))
        let back = try JSONDecoder().decode(Vault.self, from: try JSONEncoder().encode(vault))
        guard case .typed(let form)? = back.keptPlace?.form else {
            Issue.record("The form went")
            return
        }
        #expect(form == kept)
        let read = form.read(Boxes.self)
        #expect(read == boxes)
        // Another form's boxes, or a later build's, are left alone.
        #expect(form.read([Int].self) == nil)
    }

    @Test func itIsListedAndGoesAfterADay() throws {
        let kept = try #require(KeptTyped(.replace, title: "Water filter", fields: Boxes(name: "Water filter")))
        let place = KeptPlace(savedAt: Self.saved, form: .typed(kept))
        #expect(place.listing == "Something that needs replacing, \u{201C}Water filter\u{201D}")
        #expect(!place.isEmpty && place.isExpired(now: Self.saved.addingTimeInterval(24 * 60 * 60)))
        for kind in KeptTyped.Kind.allCases { #expect(!kind.words.isEmpty) }
        #expect(KeptTyped.Kind.allCases.filter { $0.isMoney } == [.bill, .budgets])
    }

    /// A vault from before this opens, with whatever it had kept.
    @Test func anOlderVaultOpens() throws {
        var vault = Vault()
        vault.keptPlace = KeptPlace(savedAt: Self.saved, askDraft: "What's on?", form: .reminder(KeptReminder(
            existingID: nil, person: nil, title: "Pack the kit", hasDue: false, hasTime: false, due: Self.saved, repeats: .never, listID: "")))
        let data = try JSONEncoder().encode(vault)
        let back = try JSONDecoder().decode(Vault.self, from: data)
        #expect(back.keptPlace == vault.keptPlace)
        // One with nothing kept at all, too.
        let bare = try JSONDecoder().decode(Vault.self, from: try JSONEncoder().encode(Vault()))
        #expect(bare.keptPlace == nil)
    }

    /// A form a later build kept is dropped, and the rest of the place stays.
    @Test func aKindThisBuildDoesNotKnowIsDropped() throws {
        let kept = try #require(KeptTyped(.aim, title: "Walks", fields: Boxes(name: "Walks")))
        let place = KeptPlace(savedAt: Self.saved, askDraft: "What's on?", form: .typed(kept))
        let text = String(decoding: try JSONEncoder().encode(place), as: UTF8.self).replacingOccurrences(of: "\"aim\"", with: "\"kite\"")
        let back = try JSONDecoder().decode(KeptPlace.self, from: Data(text.utf8))
        #expect(back.form == nil && back.askDraft == "What's on?")
    }

    @Test func codesAndHardWordsAreNeverKept() {
        #expect(KeptTyped(.replace, fields: Boxes(name: "Boiler", note: "Your verification code is 482913")) == nil)
        #expect(KeptTyped(.nextWeek, fields: "I want to kill myself") == nil)
        #expect(KeptTyped(.nextWeek, fields: "Fewer clubs") != nil)
    }

    /// With amounts, a money form is only in the money lock's own file, and a store made before this opens.
    @Test func aMoneyFormWaitsInTheLockedStore() throws {
        var store = MoneyStore()
        let older = String(decoding: try JSONEncoder().encode(store), as: UTF8.self)
        #expect(!older.contains("\"form\""))
        let opened = try JSONDecoder().decode(MoneyStore.self, from: Data(older.utf8))
        #expect(opened.form == nil)
        store.form = KeptTyped(.budgets, fields: [MoneyCategory.groceries: "400"])
        let back = try JSONDecoder().decode(MoneyStore.self, from: try JSONEncoder().encode(store))
        #expect(back.form == store.form && back.form != nil)
    }

    /// Read from the source: the amounts are sealed while money is open, and never go into the vault with the lock on.
    @Test func amountsStayBehindTheMoneyLock() throws {
        let money = try OutsideClearingSourceTests.source("Shared/Model/AppModel+Money.swift")
        let close = try #require(OutsideClearingSourceTests.body(of: "func closeMoney()", in: money))
        let seals = try #require(close.range(of: "sealMoneyForm()")), forgets = try #require(close.range(of: "moneyOpen = nil"))
        #expect(seals.lowerBound < forgets.lowerBound)
        let form = try OutsideClearingSourceTests.source("Shared/Views/KeepsTyped.swift")
        #expect(form.contains("intoVault: model.placeKeeper.isPacking"))
        #expect(form.contains("isBare ? withoutAmounts?(typed) : typed"))
        let place = try OutsideClearingSourceTests.source("Shared/Model/AppModel+KeptPlace.swift")
        #expect(place.contains("for writer in writers where !(writer.isMoney && moneyIsSealed)"))
        let pack = try #require(OutsideClearingSourceTests.body(of: "func pack(into place: inout KeptPlace)", in: place))
        let starts = try #require(pack.range(of: "isPacking = true")), writes = try #require(pack.range(of: "writer.write(&place)"))
        #expect(starts.lowerBound < writes.lowerBound)
    }

    /// With the money lock on, an amount is only ever written behind it, whether or not sealing it worked.
    @Test func amountsNeverGoIntoTheVaultWithTheLockOn() {
        for kind in [KeptTyped.Kind.bill, .budgets] {
            #expect(kind.losesAmounts(lockIsOn: true, isOpen: true, intoVault: true))
            #expect(kind.losesAmounts(lockIsOn: true, isOpen: false, intoVault: true))
            #expect(kind.losesAmounts(lockIsOn: true, isOpen: false, intoVault: false))
            // Behind the lock, while it is open.
            #expect(!kind.losesAmounts(lockIsOn: true, isOpen: true, intoVault: false))
            #expect(!kind.losesAmounts(lockIsOn: false, isOpen: true, intoVault: true))
        }
        #expect(!KeptTyped.Kind.gift.losesAmounts(lockIsOn: true, isOpen: false, intoVault: true))
    }
}
