import Foundation
import Testing
@testable import InglenookCore

/// What "Invite an adult" says when iCloud won't get the invite ready, and how long it may take to say it.
@Suite("Why an invite isn't ready")
struct FamilyInviteTroubleTests {
    @Test func aLapsedSignInSaysWhatToDo() {
        #expect(FamilyInviteTrouble.signInAgain.words == "iCloud needs you to sign in again. Open Settings and tap your name.")
        // The Mac's own sheet shows the same words.
        #expect(FamilyInviteTrouble.signInAgain.localizedDescription == FamilyInviteTrouble.signInAgain.words)
    }

    @Test func everyReasonHasItsOwnPlainWords() {
        let all = FamilyInviteTrouble.allCases.map { $0.words }
        #expect(Set(all).count == all.count)
        for words in all {
            #expect(words.hasSuffix(".") && !words.contains("\u{2014}"), "\(words)")
            for jargon in ["CloudKit", "CKError", "zone", "server", "error", "authenticat"] {
                #expect(!words.contains(jargon), "\(words) says \(jargon)")
            }
        }
    }

    @Test func whatTheAccountSaysWinsOverARefusalOrSilence() {
        for vague in [FamilyInviteTrouble.tookTooLong, .notAllowed, .busy, .spaceGone, .other, .signInAgain] {
            #expect(vague.given(.signInAgain) == .signInAgain)
            #expect(vague.given(.signedOut) == .signedOut)
            #expect(vague.given(.restricted) == .restricted)
            #expect(vague.given(.ready) == vague && vague.given(.unknown) == vague)
        }
        for plain in [FamilyInviteTrouble.offline, .storageFull, .needsUpdate, .needsVerification, .locked, .noLink] {
            for standing in ICloudStanding.allCases { #expect(plain.given(standing) == plain) }
        }
    }

    /// "Start a family" says these too, so none of them may talk of an invite.
    @Test func whatStartingAFamilySaysIsNotAboutAnInvite() {
        for trouble in FamilyInviteTrouble.allCases where !trouble.isAboutTheInvite { #expect(!trouble.words.contains("invite"), "\(trouble)") }
        #expect(!FamilyInviteTrouble.signInAgain.isAboutTheInvite && !FamilyInviteTrouble.signedOut.isAboutTheInvite)
        #expect(FamilyInviteTrouble.other.isAboutTheInvite && FamilyInviteTrouble.noLink.isAboutTheInvite)
    }

    @Test func onlyAnAccountThatCanBeUsedGoesOnToAsk() {
        #expect(ICloudStanding.ready.trouble == nil && ICloudStanding.unknown.trouble == nil)
        #expect(ICloudStanding.signInAgain.trouble == .signInAgain)
        #expect(ICloudStanding.signedOut.trouble == .signedOut)
        #expect(ICloudStanding.restricted.trouble == .restricted)
    }
}

@Suite("A limit on waiting")
struct TimeLimitTests {
    private struct Refused: Error, Equatable {}

    @Test func anAnswerInTimeComesBack() async throws {
        let answer = try await TimeLimit.within(.seconds(30)) { 7 }
        #expect(answer == 7)
    }

    @Test func aRefusalComesBackAsItIs() async {
        await #expect(throws: Refused()) {
            try await TimeLimit.within(.seconds(30)) { () async throws -> Int in throw Refused() }
        }
    }

    /// The work here never notices it was asked to stop, as a request that waits for an answer doesn't.
    @Test func silenceEndsWhenTheTimeIsUp() async {
        let started = ContinuousClock.now
        await #expect(throws: TookTooLong()) {
            try await TimeLimit.within(.milliseconds(50)) { () async throws -> Int in
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    DispatchQueue.global().asyncAfter(deadline: .now() + 5) { continuation.resume() }
                }
                return 1
            }
        }
        #expect(ContinuousClock.now - started < .seconds(4))
    }
}
