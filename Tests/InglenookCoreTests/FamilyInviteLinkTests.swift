import Foundation
import Testing
@testable import InglenookCore

/// The way in for the other adult (29 Dec 2026). Michael copied an invite's link and there was nowhere to put
/// it, and nothing in the app received one that was tapped: the function that should was never called.
@Suite("A family invite's link")
struct FamilyInviteLinkTests {
    @Test func findsTheLinkInWhatWasPasted() {
        let link = "https://www.icloud.com/share/0a1B2c3D4e5F#Inglenook_family"
        #expect(FamilyInviteLink.url(in: link)?.absoluteString == link)
        #expect(FamilyInviteLink.url(in: "  \(link)\n")?.absoluteString == link)
        #expect(FamilyInviteLink.url(in: "Join our family in Inglenook\n\(link)\nSam")?.absoluteString == link)
        #expect(FamilyInviteLink.url(in: "<https://icloud.com/share/0a1B2c3D4e5F>") != nil)
    }

    @Test func nothingElseIsLookedUp() {
        for text in ["", "123456", "https://example.com/share/abc", "http://www.icloud.com/share/abc", "https://www.icloud.com/share/",
                     "https://www.icloud.com/notes/abc", "https://www.icloud.com.example.com/share/abc", "https://www.icloud.com@example.com/share/abc",
                     "https://sam@www.icloud.com/share/abc", "https://www.icloud.com:8443/share/abc"] {
            #expect(FamilyInviteLink.url(in: text) == nil, "\(text)")
        }
    }

    @Test func aTappedInviteReachesTheFamilyScreen() throws {
        let delegate = try OutsideClearingSourceTests.source("Shared/Sources/FamilyInviteDelegate.swift")
        #expect(delegate.contains("connectionOptions.cloudKitShareMetadata"), "Inglenook opened by the link")
        #expect(delegate.contains("userDidAcceptCloudKitShareWith"), "Inglenook already running")
        #expect(!delegate.contains("CKContainer(") && !delegate.contains(".accept("), "Nothing is accepted without a tap")
        let app = try OutsideClearingSourceTests.source("Shared/InglenookApp.swift")
        #expect(app.contains("@UIApplicationDelegateAdaptor(FamilyInviteAppDelegate.self)"))
        // Over whatever is in front, or a sheet already open would hold it back.
        #expect(try OutsideClearingSourceTests.source("Shared/Views/HomeTalk.swift").contains("familyInviteSheet(when: isInFront)"))
        #expect(try OutsideClearingSourceTests.source("project.yml").contains("CKSharingSupported: true"))
        #expect(try OutsideClearingSourceTests.source("Shared/Views/FamilyView.swift").contains("FamilyPasteInviteSection("))
    }

    @Test func aLinkIsLookedUpOnlyWithFamilyOn() throws {
        let transport = try OutsideClearingSourceTests.source("Shared/Sources/FamilyCloudKit.swift")
        let lookUp = try #require(OutsideClearingSourceTests.body(of: "static func lookUp(", in: transport))
        let asked = try #require(lookUp.range(of: "MultiDevice.allows(.family")), made = try #require(lookUp.range(of: "CKContainer("))
        #expect(asked.lowerBound < made.lowerBound)
    }

    /// The button is drawn from what is in the vault. A container is made once Invite is tapped, or on the Mac once
    /// a way to send it is picked.
    @Test func showingTheButtonMakesNoContainer() throws {
        let model = try OutsideClearingSourceTests.source("Shared/Model/AppModel+Family.swift")
        let may = try #require(OutsideClearingSourceTests.body(of: "var mayInviteToFamily: Bool", in: model))
        #expect(may.contains("isReadyToInvite") && may.contains("FamilyState.mayUseICloud(policy:"))
        #expect(!may.contains("FamilyCloudKitTransport") && !may.contains("CKContainer"))
        #expect(model.contains("var familyInvite: FamilyInvite? { mayInviteToFamily ? FamilyInvite() : nil }"))
        let prepare = try #require(OutsideClearingSourceTests.body(of: "func prepareFamilyInvite()", in: model))
        #expect(prepare.contains("mayInviteToFamily") && prepare.contains("FamilyCloudKitTransport.make(policy:"))
        let screen = try OutsideClearingSourceTests.source("Shared/Views/FamilyView.swift")
        #expect(!screen.contains("FamilyCloudKitTransport") && !screen.contains("CKContainer"))
    }

    @Test func onlyTheOrganisersPhoneInvitesAndNotWhileTheSpaceHasGone() async throws {
        var phones = try await FamilyWiringTests.phones()
        #expect(phones.sam.isReadyToInvite && !phones.alex.isReadyToInvite && !FamilyState().isReadyToInvite)
        await phones.cloud.setHidden(true)
        await phones.syncSam()
        #expect(phones.sam.spaceGoneNotice != nil && !phones.sam.isReadyToInvite)
        await phones.cloud.setHidden(false)
        await phones.syncSam()
        #expect(phones.sam.isReadyToInvite)
    }

    /// Michael's first try, 29 Dec 2026: "A link couldn't be created for you to share." The zone was saved again
    /// after it had been shared, and the share was made while iOS's sheet waited for it.
    @Test func theShareIsLookedForBeforeAnythingIsSaved() throws {
        let transport = try OutsideClearingSourceTests.source("Shared/Sources/FamilyCloudKit.swift")
        let make = try #require(OutsideClearingSourceTests.body(of: "func findOrMakeShare()", in: transport))
        let looked = try #require(make.range(of: "try await savedShare()")), missing = try #require(make.range(of: ".zoneNotFound"))
        let zone = try #require(make.range(of: "try await saveZone()")), share = try #require(make.range(of: "CKShare(recordZoneID:"))
        #expect(looked.lowerBound < missing.lowerBound && missing.lowerBound < zone.lowerBound && zone.lowerBound < share.lowerBound)
        #expect(make.components(separatedBy: "saveZone()").count == 2 && !make.contains("modifyRecordZones("))
        #expect(make.contains("share.publicPermission = .none"))
        let sheet = try OutsideClearingSourceTests.source("Shared/Views/FamilyShareSheet.swift")
        #expect(sheet.contains("[.allowPrivate, .allowReadWrite]") && !sheet.contains("allowPublic"))
    }

    /// Whoever taps Invite is answered: the wait has an end, and a share with no link is never handed to the sheet.
    @Test func gettingReadyEndsAndNeverGivesAnEmptySheet() throws {
        let transport = try OutsideClearingSourceTests.source("Shared/Sources/FamilyCloudKit.swift")
        let prepare = try #require(OutsideClearingSourceTests.body(of: "func prepareShare()", in: transport))
        #expect(prepare.contains("TimeLimit.within(Self.inviteLimit)") && prepare.contains("throw FamilyInviteTrouble("))
        let saved = try #require(OutsideClearingSourceTests.body(of: "func savedShare()", in: transport))
        #expect(saved.contains("share.url != nil"))
        let make = try #require(OutsideClearingSourceTests.body(of: "func findOrMakeShare()", in: transport))
        #expect(make.contains("saved.url != nil"))
        // Starting a family says a lapsed sign-in in the same words, and ends its wait too.
        let start = try #require(OutsideClearingSourceTests.body(of: "func makeZone()", in: transport))
        #expect(start.contains("TimeLimit.within(Self.inviteLimit)") && start.contains("FamilyInviteTrouble(error).given("))
    }
}
