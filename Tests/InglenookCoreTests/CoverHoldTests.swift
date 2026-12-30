import Foundation
import Testing
@testable import InglenookCore

/// The cover over Inglenook in the app switcher, and the one time it waits: behind a permission prompt Inglenook has just
/// asked for (Michael's decision, 30 Dec 2026).
@Suite("The privacy cover")
struct CoverHoldTests {
    private static func covers(_ hold: CoverHold, isUnlocked: Bool = true, isActive: Bool = false, inBackground: Bool = false, at now: TimeInterval) -> Bool {
        hold.covers(isUnlocked: isUnlocked, isActive: isActive, inBackground: inBackground, at: now)
    }

    @Test func withNothingBeingAskedItCoversWheneverInglenookIsntInFront() {
        let hold = CoverHold()
        #expect(Self.covers(hold, at: 0) && Self.covers(hold, inBackground: true, at: 0))
        #expect(!Self.covers(hold, isActive: true, at: 0))
        // The lock screen shows nothing private.
        #expect(!Self.covers(hold, isUnlocked: false, at: 0) && !Self.covers(hold, isUnlocked: false, inBackground: true, at: 0))
    }

    @Test func itWaitsBetweenTheAskAndItsAnswer() {
        var hold = CoverHold()
        hold.asked(at: 100)
        #expect(!Self.covers(hold, at: 100) && !Self.covers(hold, at: 130))
        hold.answered(at: 130)
        // A moment for Inglenook to be back in front, and no more.
        #expect(!Self.covers(hold, at: 130.5) && Self.covers(hold, at: 131))
    }

    @Test func itNeverWaitsInTheBackground() {
        var hold = CoverHold()
        hold.asked(at: 100)
        // The picture is taken as Inglenook goes there, with the prompt still up.
        #expect(Self.covers(hold, inBackground: true, at: 101))
        hold.wentToBackground()
        // Back again with the prompt still up: covered until Inglenook is in front.
        #expect(Self.covers(hold, at: 102) && !hold.isHeld(at: 102))
        // The answer to that prompt starts no wait of its own.
        hold.answered(at: 103)
        #expect(Self.covers(hold, at: 103))
    }

    @Test func itWaitsAMinuteAtMost() {
        var hold = CoverHold()
        hold.asked(at: 100)
        #expect(!Self.covers(hold, at: 159) && Self.covers(hold, at: 160))
        #expect(hold.left(at: 130) == 30 && hold.left(at: 200) == 0 && CoverHold().left(at: 0) == nil)
        // An answer at the last moment doesn't make it longer.
        hold.answered(at: 159.5)
        #expect(Self.covers(hold, at: 160))
        #expect(CoverHold.longest <= 60 && CoverHold.settling <= 1)
    }

    @Test func onePromptAfterAnotherIsOneWaitEach() {
        var hold = CoverHold()
        hold.asked(at: 100)
        hold.answered(at: 110)
        hold.asked(at: 110.2)
        #expect(!Self.covers(hold, at: 169) && Self.covers(hold, at: 170.2))
    }

    /// The prompt takes a window out of front once. A second time is something else, such as the app switcher.
    @Test func itWaitsForThePromptAndNothingElse() {
        var hold = CoverHold()
        hold.asked(at: 100)
        hold.wentInactive("one", at: 100.2)
        #expect(!Self.covers(hold, at: 101))
        // Another window goes behind the same prompt.
        hold.wentInactive("two", at: 101)
        #expect(!Self.covers(hold, at: 102))
        hold.wentInactive("one", at: 105)
        #expect(Self.covers(hold, at: 105) && !hold.isHeld(at: 105))
        // The next prompt has a wait of its own.
        hold.asked(at: 110)
        hold.wentInactive("one", at: 110.2)
        #expect(!Self.covers(hold, at: 111))
    }

    @Test func afterTheAnswerAnythingElseIsCoveredAtOnce() {
        var hold = CoverHold()
        hold.asked(at: 100)
        hold.wentInactive("one", at: 100.2)
        hold.answered(at: 110)
        #expect(!Self.covers(hold, at: 110.1))
        hold.wentInactive("one", at: 110.3)
        #expect(Self.covers(hold, at: 110.3))
        // With nothing being asked it changes nothing.
        var idle = CoverHold()
        idle.wentInactive("one", at: 0)
        #expect(idle == CoverHold())
    }

    /// The window is there before it is needed, and the prompt is told of each window that goes out of front.
    @Test func theCoverIsMadeBeforeItIsNeeded() throws {
        let cover = try OutsideClearingSourceTests.source("Shared/PrivacyCoverWindow.swift")
        #expect(cover.contains("PrivacyCoverWindows.shared.uncover(scene)\n                PrivacyCoverWindows.shared.prepare(scene)"))
        #expect(cover.contains("PermissionPrompt.shared.wentInactive(scene.session.persistentIdentifier)\n                PrivacyCoverWindows.shared.cover(scene)"))
        #expect(cover.contains("host.view.layoutIfNeeded()"))
    }

    /// The app asks this and nothing else, tells it when Inglenook goes to the background, and says a prompt is coming only
    /// where iOS will show one.
    @Test func theAppCoversByThisRuleAlone() throws {
        let cover = try OutsideClearingSourceTests.source("Shared/PrivacyCoverWindow.swift")
        #expect(cover.contains("hold.covers(isUnlocked: shouldCover()"))
        #expect(cover.contains("PermissionPrompt.shared.wentToBackground()\n                PrivacyCoverWindows.shared.cover(scene, inBackground: true)"))
        #expect(cover.contains("PermissionPrompt.shared.ended ="))
        #expect(try OutsideClearingSourceTests.source("Shared/InglenookApp.swift").contains("PermissionPrompt.shared.hold.covers("))
        let asking = try RepositoryRulesTests.swiftFiles(in: ["Shared"]).filter { $0.source.contains("PermissionPrompt.shared.ask(") }
        #expect(Set(asking.map { ($0.path as NSString).lastPathComponent })
            == ["DeviceSources.swift", "PhotoLibrarySource.swift", "TravelTimes.swift", "HealthNutritionStore.swift"])
        for file in asking {
            for call in file.source.components(separatedBy: "PermissionPrompt.shared.ask(").dropFirst() { #expect(call.hasPrefix("willShow: "), "\(file.path)") }
        }
    }
}
