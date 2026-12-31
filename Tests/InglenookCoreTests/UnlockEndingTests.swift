import Foundation
@testable import InglenookCore
import Testing

/// The lock screen says something only once something has gone wrong, and shows nothing but itself.
@Suite("How unlocking ended") struct UnlockEndingTests {
    @Test func puttingItAwayIsNeverAnError() {
        #expect(UnlockEnding.putAway.line(byTap: true) == nil)
        #expect(UnlockEnding.putAway.line(byTap: false) == nil)
    }

    @Test func aMissIsSaidOnlyAfterATap() throws {
        #expect(UnlockEnding.notRecognised.line(byTap: false) == nil)
        let line = try #require(UnlockEnding.notRecognised.line(byTap: true))
        #expect(line.contains("Try again"))
    }

    @Test func whatThePersonHasToPutRightIsSaidAtOnce() throws {
        let noPasscode = try #require(UnlockEnding.noPasscode.line(byTap: false))
        #expect(noPasscode.contains("passcode"))
        #expect(UnlockEnding.failed("Face ID is locked.").line(byTap: false) == "Inglenook couldn't unlock. Face ID is locked.")
    }

    @Test func theSetUpOpensOnceAndNeverOverTheLock() {
        // Locked, the vault in memory is a fresh one, whatever has been set up.
        let locked = Vault.fresh.app
        #expect(!locked.opensSetUp(unlocked: false))
        #expect(locked.opensSetUp(unlocked: true))
        #expect(!AppSettings(setupHidden: true).opensSetUp(unlocked: true))
        #expect(!AppSettings(welcomeSeen: true).opensSetUp(unlocked: true))
    }

    /// The button stays its own colour as it unlocks: turned off, iOS greys it and its white words can't be read.
    @Test func theUnlockButtonIsNeverGrey() throws {
        let app = try OutsideClearingSourceTests.source("Shared/InglenookApp.swift")
        let lock = try #require(app.range(of: "struct LockView: View"))
        #expect(!app[lock.lowerBound...].contains(".disabled("))
        #expect(try OutsideClearingSourceTests.source("Shared/Views/HomeActions.swift").contains("opensSetUp(unlocked: model.state == .unlocked)"))
    }
}
