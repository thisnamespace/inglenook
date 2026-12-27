import Foundation
import Testing
@testable import InglenookCore

/// Stage 3, D3: the organiser's voice, offered on the other adult's phone and used only on their tap.
/// Invented family: Sam (organiser) and Alex, with Ella and Noah (rule 7).
@Suite("Family voice")
struct FamilyVoiceTests {
    static let now = FamilyWiringTests.now
    static let mix = MadeVoice(name: "Sunday best", parts: [.init(.george, 6), .init(.emma, 4)], accent: .british, pace: 0.95,
                               manner: .warm)!

    static func packFile(name: String = "Bright and brisk") throws -> Data {
        let fields: [String: Any] = ["format": "inglenook-voice", "version": 1, "name": name, "style": VoicePackTests.style]
        return try JSONSerialization.data(withJSONObject: fields)
    }

    /// Sam shares a voice and both phones sync.
    static func shared(_ voice: MadeVoice) async throws -> FamilyWiringTests.Phones {
        var phones = try await FamilyWiringTests.phones()
        try phones.sam.replica?.shareVoice(voice, now: now)
        await phones.syncSam()
        await phones.syncAlex()
        return phones
    }

    // MARK: Refused at the gate

    @Test(arguments: [MadeVoice.family, MadeVoice.familyMale])
    func aVoiceFromARecordingIsRefusedAtTheGate(voice: MadeVoice) async throws {
        var phones = try await FamilyWiringTests.phones()
        let sam = try #require(phones.sam.replica?.memberID)
        let pick = SharedVoicePick(voice, from: sam)
        #expect(pick.isRecorded)
        let decision = FamilyShareGate.check(.voicePick(pick), me: sam, members: phones.sam.replica!.members)
        #expect(decision == .refused(FamilyVoiceWords.recorded))
        #expect(throws: FamilyReplicaError.refused(FamilyVoiceWords.recorded)) { try phones.sam.replica?.shareVoice(voice, now: Self.now) }
        // Nor can one be written into a record by hand, or read from one.
        #expect(throws: FamilyModelError.self) { try FamilyRecord(item: .voicePick(pick), counter: 1, deviceID: UUID()).encoded() }
        await phones.syncSam()
        #expect(try await FamilyWiringTests.openedRecords(phones.cloud, with: phones.sam).keys.allSatisfy { !$0.hasPrefix("voice.") })
    }

    @Test func noBrainMayShareAVoice() {
        #expect(FamilyRules.mayShare(.voicePick, by: .assistant) != .allowed)
        #expect(FamilyRules.mayShare(.recordedVoice, by: .user) == .refused(FamilyVoiceWords.recorded))
    }

    @Test func onlyTheOrganiserSharesAVoiceAndOnlyTheirOwn() async throws {
        var phones = try await FamilyWiringTests.phones()
        #expect(throws: FamilyReplicaError.self) { try phones.alex.replica?.shareVoice(Self.mix, now: Self.now) }
        let alex = try #require(phones.alex.replica?.memberID)
        let sam = try #require(phones.sam.replica?.memberID)
        #expect(FamilyShareGate.check(.voicePick(SharedVoicePick(Self.mix, from: alex)), me: sam, members: phones.sam.replica!.members)
                != .allowed)
    }

    // MARK: Offered, and used only on a tap

    @Test func anOfferWaitsAndTheVoiceDoesNotChangeUntilTheTap() async throws {
        var phones = try await Self.shared(Self.mix)
        let before = VoiceSettings(identifier: "com.apple.voice.premium.en-GB.Serena")
        var voice = before

        let offer = try #require(phones.alex.voiceOffer(current: voice))
        #expect(offer.fromName == "Sam" && offer.pick.name == "Sunday best")
        // Syncing again changes nothing on Alex's phone: only the tap does.
        await phones.syncAlex()
        #expect(voice == before)
        #expect(phones.alex.voiceOffer(current: voice) == offer)

        let result = voice.use(offer)
        guard case .applied(let id) = result else { Issue.record("Not applied: \(result)"); return }
        #expect(voice.speaksWith == id)
        let used = try #require(voice.madeVoice)
        #expect(used.parts == Self.mix.parts && used.pace == 0.95 && used.manner == .warm && used.kind == .mix)
        // Kept with the voices made here, to change or delete (rule 6), and no longer offered.
        #expect(voice.made.count == 1)
        #expect(phones.alex.voiceOffer(current: voice) == nil)
        // Using it twice doesn't add a second copy.
        #expect(voice.use(offer) == .applied(id) && voice.made.count == 1)
    }

    @Test func notNowIsNotAskedAgainUntilTheOrganiserChangesTheirVoice() async throws {
        var phones = try await Self.shared(Self.mix)
        let offer = try #require(phones.alex.voiceOffer(current: .automatic))
        phones.alex.answerVoiceOffer(offer)
        #expect(phones.alex.voiceOffer(current: .automatic) == nil)

        try phones.sam.replica?.shareVoice(MadeVoice.crispAndCheerful, now: Self.now)
        await phones.syncSam()
        await phones.syncAlex()
        #expect(phones.alex.voiceOffer(current: .automatic)?.pick.name == MadeVoice.Starter.crispAndCheerful)
    }

    @Test func theOrganiserIsNotOfferedTheirOwnVoice() async throws {
        let phones = try await Self.shared(Self.mix)
        #expect(phones.sam.voiceOffer(current: .automatic) == nil)
        #expect(phones.sam.replica?.myVoicePick?.name == "Sunday best")
    }

    @Test func aMixTravelsAsItsRecipeAndNoSound() async throws {
        let phones = try await Self.shared(Self.mix)
        let records = try await FamilyWiringTests.openedRecords(phones.cloud, with: phones.sam)
        let record = try #require(records.first { $0.key.hasPrefix("voice.") }?.value)
        guard case .voicePick(let pick) = record.item else { Issue.record("Not a voice"); return }
        #expect(pick.kind == .mix && pick.pack == nil && pick.parts == Self.mix.parts)
    }

    // MARK: Voice packs

    @Test func aPackTravelsByItsFingerprintAndNeverItsNumbers() async throws {
        let pack = try VoicePack.read(Self.packFile())
        let phones = try await Self.shared(pack)
        let records = try await FamilyWiringTests.openedRecords(phones.cloud, with: phones.sam)
        let record = try #require(records.first { $0.key.hasPrefix("voice.") }?.value)
        let bytes = try record.encoded()
        guard case .voicePick(let pick) = record.item else { Issue.record("Not a voice"); return }
        #expect(pick.pack == pack.pack?.fingerprint && pick.pack?.count == 64)
        // The pack's numbers aren't in the record.
        #expect(String(decoding: bytes, as: UTF8.self).contains("style") == false)
    }

    @Test func aPackThisPhoneHasNotGotSaysSoInsteadOfApplying() async throws {
        let pack = try VoicePack.read(Self.packFile())
        let phones = try await Self.shared(pack)
        var voice = VoiceSettings.automatic
        let before = voice
        let offer = try #require(phones.alex.voiceOffer(current: voice))
        #expect(offer.detail.contains("voice pack"))
        #expect(voice.use(offer) == .packMissing)
        #expect(FamilyVoiceResult.packMissing.message?.contains("hasn't got that voice pack") == true)
        #expect(voice == before)
    }

    @Test func aPackThisPhoneHasIsUsedOnTheTap() async throws {
        let samsPack = try VoicePack.read(Self.packFile())
        let phones = try await Self.shared(samsPack)
        // Alex added the same file under another name: the fingerprint matches all the same.
        var voice = VoiceSettings.automatic
        try voice.add(try VoicePack.read(Self.packFile(name: "Sam's pick")), agreed: true, at: Self.now)
        let offer = try #require(phones.alex.voiceOffer(current: voice))
        let result = voice.use(offer)
        #expect(result == .applied(voice.packs[0].id))
        #expect(voice.madeVoice?.name == "Sam's pick" && voice.made.count == 1)
        #expect(phones.alex.voiceOffer(current: voice) == nil)
    }

    @Test func aFullListSaysSoAndChangesNothing() async throws {
        let phones = try await Self.shared(Self.mix)
        var voice = VoiceSettings.automatic
        for index in 0..<VoiceSettings.mostMade {
            voice.save(MadeVoice(name: "Voice \(index)", parts: [.init(.heart, 1 + index % 10), .init(.emma, 1 + index / 10)])!)
        }
        let before = voice
        let offer = try #require(phones.alex.voiceOffer(current: voice))
        #expect(voice.use(offer) == .full)
        #expect(voice == before)
    }

    @Test func stoppingTakesTheOfferAway() async throws {
        var phones = try await Self.shared(Self.mix)
        try phones.sam.replica?.stopSharingVoice(now: Self.now)
        await phones.syncSam()
        await phones.syncAlex()
        #expect(phones.alex.voiceOffer(current: .automatic) == nil)
    }

    @Test func theAnswerIsKeptInTheVault() async throws {
        var phones = try await Self.shared(Self.mix)
        let offer = try #require(phones.alex.voiceOffer(current: .automatic))
        phones.alex.answerVoiceOffer(offer)
        let back = try JSONDecoder().decode(FamilyState.self, from: JSONEncoder().encode(phones.alex))
        #expect(back.voiceAnswered == offer.id)
        #expect(back.voiceOffer(current: .automatic) == nil)
    }
}
