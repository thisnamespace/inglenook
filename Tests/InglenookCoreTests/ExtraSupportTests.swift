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

    // MARK: The spoken clip

    var medication: CheckIn {
        CheckIn(id: "med", subject: .own(question: "Have you taken your morning medication?"), person: "Sam Rivers",
                start: 8 * 60, lastAsk: 11 * 60, keepAsking: true, steps: [.banner, .voice, .voiceTwice],
                shrinkingGap: true, created: date("2026-12-07T00:00:00Z"))
    }

    @Test func atCountsOnlyAClipSaysAFirstNameAndNoQuestion() {
        #expect(CheckInPlanner.clipText(medication, step: .voice, level: .summary) == "Sam, check-in.")
        #expect(CheckInPlanner.clipText(medication, step: .voiceTwice, level: .summary) == "Sam, check-in. Sam, check-in.")
        var nobody = medication
        nobody.person = nil
        #expect(CheckInPlanner.clipText(nobody, step: .voice, level: .summary) == "Check-in.")
        for clip in CheckInPlanner.clips(checkIns: [medication], level: .summary) {
            #expect(!clip.text.contains("medication"))
            #expect(!clip.text.contains("Rivers"))
        }
    }

    @Test func atTitlesAClipSaysTheQuestionAndWithTheBriefingOffThereIsNone() {
        #expect(CheckInPlanner.clipText(medication, step: .voice, level: .details) == "Sam, Have you taken your morning medication?")
        #expect(CheckInPlanner.clipText(medication, step: .banner, level: .details) == nil)
        #expect(CheckInPlanner.clips(checkIns: [medication], level: .off).isEmpty)
    }

    @Test func aClipsFileNameSaysNothingAndChangesWithTheWords() {
        let clips = CheckInPlanner.clips(checkIns: [medication], level: .details)
        #expect(clips.map(\.step) == [.voice, .voiceTwice])
        for clip in clips {
            #expect(clip.file.hasPrefix(CheckInPlanner.clipPrefix))
            #expect(clip.file.hasSuffix(".caf"))
            #expect(!clip.file.contains("med"))
            #expect(!clip.file.lowercased().contains("sam"))
        }
        let counts = CheckInPlanner.clips(checkIns: [medication], level: .summary)
        #expect(Set(clips.map(\.file)).isDisjoint(with: counts.map(\.file)))
    }

    @Test func aDeletedCheckInOrOneWithStrongerAsksOffWantsNoClip() {
        #expect(CheckInPlanner.clips(checkIns: [], level: .details).isEmpty)
        let plain = ExtraSupport(asked: true, features: [.keepAsking]).applied(to: medication)
        #expect(plain.steps == [.banner])
        #expect(!plain.shrinkingGap)
        #expect(CheckInPlanner.clips(checkIns: [plain], level: .details).isEmpty)
    }

    @Test func aClipLongerThanIOSPlaysIsNotKept() {
        #expect(CheckInPlanner.clipFits(seconds: 4))
        #expect(CheckInPlanner.clipFits(seconds: 29))
        #expect(!CheckInPlanner.clipFits(seconds: 29.5))
        #expect(!CheckInPlanner.clipFits(seconds: 0))
    }
}
