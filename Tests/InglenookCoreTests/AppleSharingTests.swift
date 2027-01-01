import Testing
@testable import InglenookCore

@Suite("What Apple may be sent")
struct AppleSharingTests {
    @Test func everyStepSaysWhatToDoAndWhy() {
        for isMac in [false, true] {
            let steps = AppleSharing.steps(isMac: isMac)
            #expect(Set(steps.map(\.id)).count == steps.count && steps.count == 4)
            #expect(steps.allSatisfy { !$0.title.isEmpty && !$0.why.isEmpty })
        }
    }

    /// iOS lets no app look, so nothing may say that it has.
    @Test func itNeverClaimsToHaveChecked() {
        #expect(AppleSharing.cannotSee.contains("doesn't let Inglenook see or change"))
        let words = AppleSharing.steps(isMac: false).map { $0.title + $0.why }.joined() + AppleSharing.intro
        for claim in ["Inglenook checked", "verified", "is off"] { #expect(!words.contains(claim)) }
    }
}
