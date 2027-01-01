import Foundation
import Testing
@testable import InglenookCore

// What may go to Claude by what was found in a picture (Michael's decision, 1 Jan 2027). Everything here is invented (rule 7).
@Suite("What was found in a picture")
struct PictureRuleTests {
    private static let never: [PictureFound] = [.code, .secret, .notChecked]

    private static func picture(_ found: Set<PictureFound> = []) -> AskAttachment {
        AskAttachment(content: .picture(FoodPhotoTests.clean()), found: found)
    }

    @Test func nothingFoundGoesForAnyone() {
        #expect(PictureRule.standing([], isChild: false) as PictureRule.Standing == .goes)
        #expect(PictureRule.standing([Self.picture()], isChild: true) == .goes)
    }

    @Test func anAdultMayPassAFaceAndAPage() {
        #expect(PictureRule.standing([.person] as Set<PictureFound>, isChild: false) == .asks([.person]))
        #expect(PictureRule.standing([.page] as Set<PictureFound>, isChild: false) == .asks([.page]))
        #expect(PictureRule.standing([.page, .person] as Set<PictureFound>, isChild: false) == .asks([.person, .page]))
    }

    @Test(arguments: never, [false, true])
    func nobodyMayPassACodeASecretOrACheckThatDidNotRun(_ found: PictureFound, isChild: Bool) {
        #expect(PictureRule.standing([found] as Set<PictureFound>, isChild: isChild) == .stops([found]))
    }

    @Test(arguments: PictureFound.allCases)
    func aChildMayPassNothing(_ found: PictureFound) {
        #expect(PictureRule.standing([found] as Set<PictureFound>, isChild: true) == .stops([found]))
        #expect(PictureRule.stopWords(Self.picture([found]), isChild: true) != nil)
        // One clear picture beside it changes nothing.
        #expect(PictureRule.standing([Self.picture(), Self.picture([found])], isChild: true) == .stops([found]))
    }

    /// A file is a page of writing, whatever is in it.
    @Test func aChildSendsNoFile() {
        let file = AskAttachment(content: .words("Bins go out on Monday", isPDF: false))
        #expect(PictureRule.standing([file], isChild: true) == .stops([.page]))
        #expect(PictureRule.stopWords(file, isChild: true) == PictureRule.noFiles)
        #expect(PictureRule.stopWords(file, isChild: false) == nil)
    }

    @Test(arguments: never)
    func aSecretBesideAFaceStops(_ found: PictureFound) {
        #expect(PictureRule.standing([found, .person] as Set<PictureFound>, isChild: false) == .stops([found]))
        #expect(PictureRule.standing([Self.picture([.person]), Self.picture([found])], isChild: false) == .stops([found]))
    }

    @Test func everythingFoundIsNamed() {
        #expect(PictureRule.title([.person]) == "There's a person in this picture")
        #expect(PictureRule.title([.person, .page]) == "There's a person and a page of writing in this picture")
        #expect(PictureRule.title([.person, .page, .code]) == "There's a person, a page of writing, and a QR code or a barcode in this picture")
        #expect(PictureRule.title([.page], several: true) == "There's a page of writing in these pictures")
        #expect(PictureRule.consequence([.person])
            == "Claude would see their face. It goes to Claude (api.anthropic.com) with your question, and can't be called back.")
        #expect(PictureRule.consequence([.person, .page]).hasPrefix("Claude would see their face and read what is written on it. "))
        let check = EverydaySendCheck(kinds: [.face, .page], goes: "What's this?")
        #expect(check.pictureFound == [.person, .page])
        #expect(check.reason == "There's a person and a page of writing in this picture.")
        #expect(check.asks.hasPrefix(PictureRule.title([.person, .page])) && !check.asks.contains("?"), "It asks for a look, not a yes")
        // What is in the words is named as well.
        #expect(EverydaySendCheck(kinds: [.health, .face], goes: "").reason
            == "This looks like it's about someone's health. There's a person in this picture.")
    }

    @Test func aChildsWordsOfferNoWayOn() {
        #expect(PictureRule.childWords([.person]) == "There's a person in this picture, so it can't be sent. Take one without people, or ask a grown-up.")
        for found in PictureFound.allCases.map({ [$0] }) + [[.person, .page], [.person, .code, .secret]] {
            let words = PictureRule.childWords(found)
            #expect(words.contains("can't be sent") && words.hasSuffix("or ask a grown-up."))
            for way in ["crop", "anyway", "send it", "yes", "key", "settings"] {
                #expect(!words.lowercased().contains(way), "\(words)")
            }
        }
        #expect(!PictureRule.needsGrownUp.contains("key"))
    }

    /// Nobody is caught by it on the first day, and someone nobody has said is an adult counts as a child.
    @Test func aFreshInstallsOwnerIsAnAdult() {
        var vault = Vault.fresh
        vault.profiles.ensureOwner()
        #expect(vault.isAnAdultsPhone)
        let ella = FamilyProfile(name: "Ella", stage: .child, createdAt: Date(timeIntervalSince1970: 0))
        vault.profiles = ProfileBook(people: [ella], owner: ella.id)
        #expect(!vault.isAnAdultsPhone)
        vault.profiles.people[0].stage = .adult
        vault.profiles.people[0].stageIsGuessed = true
        #expect(!vault.isAnAdultsPhone && vault.costAsker == .owner)
    }
}
