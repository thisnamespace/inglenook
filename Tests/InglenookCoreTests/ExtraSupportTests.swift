import Foundation
import Testing
@testable import InglenookCore

@Suite("Extra support")
struct ExtraSupportTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    /// Invented people only.
    var routine: CheckIn {
        CheckIn(id: "morning", subject: .own(question: "Morning routine"), person: "Sam", start: 8 * 60, lastAsk: 11 * 60,
                gap: 20, keepAsking: true, created: date("2026-12-07T00:00:00Z"), routine: ["Medication", "Breakfast"])
    }

    @Test func aFreshInstallHasItOffAndUnasked() {
        #expect(Vault.fresh.extraSupport == .off)
        #expect(!Vault.fresh.extraSupport.isOn)
        #expect(!Vault.fresh.extraSupport.asked)
    }

    @Test func withAFeatureOffACheckInBehavesWithoutItAndKeepsWhatWasSaved() {
        let off = ExtraSupport(asked: true)
        let plain = off.applied(to: routine)
        #expect(!plain.keepAsking)
        #expect(plain.routineSteps.isEmpty)
        let asks = CheckInPlanner.asks(for: plain, now: date("2026-12-10T07:00:00Z"), log: .empty, level: .details, calendar: utc)
        #expect(asks.count == 1)
        // The saved check-in is untouched, so switching back on restores it.
        #expect(ExtraSupport(asked: true, features: ExtraSupport.recommended).applied(to: routine) == routine)
        #expect(ExtraSupport(asked: true, features: [.routines]).applied(to: routine).routineSteps == ["Medication", "Breakfast"])
    }

    @Test func itHoldsOnlyWhichFeaturesAreOn() throws {
        let data = try JSONEncoder().encode(ExtraSupport(asked: true, features: ExtraSupport.recommended))
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["asked", "features"])
    }

    @Test func aVaultFromBeforeTheAddOnKeepsWhatItsCheckInsUse() throws {
        var vault = Vault.fresh
        vault.checkIns = [routine]
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(vault)) as? [String: Any])
        object["extraSupport"] = nil
        let old = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(old.extraSupport == ExtraSupport(asked: true, features: ExtraSupport.recommended))

        var empty = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Vault.fresh)) as? [String: Any])
        empty["extraSupport"] = nil
        #expect(try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: empty)).extraSupport == .off)
    }
}
