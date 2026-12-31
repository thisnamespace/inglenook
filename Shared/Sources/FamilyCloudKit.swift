#if canImport(CloudKit)
import CloudKit
import CoreTransferable
import Foundation
import InglenookCore

// The family's iCloud zone, as `FamilyTransport` (docs/plans/family.md, step 5.4). Thin on purpose:
// joining, sealing, merging and keys are in `InglenookCore` and tested there with a fake iCloud.
//
// Switched off in this build: `MultiDevice` says no until the app has its iCloud entitlement and
// container, which wait for Michael's yes. `AppModel+Family` is the only caller. It keeps to this:
// - make it only through `make(policy:...)`, which gives nothing while Family is off, so a fresh
//   install contacts nothing and no transport exists until the user switches Family on;
// - use the development CloudKit environment only, until Michael says yes to production;
// - write `FamilySyncReport.sentLog(at:)` to the Sent log after every sync (rule 1);
// - keep the replica in the vault, and sync only while Inglenook is unlocked (rule 10).
//
// Fetching, saving, deleting and converting records are in `SealedZoneCloudKit`, shared with one
// person's own "Devices" zone. This keeps only the share.

final class FamilyCloudKitTransport: FamilyTransport, @unchecked Sendable {
    static let containerIdentifier = SealedZoneCloudKit.containerIdentifier
    static let zoneName = SealedZoneKind.family.zoneName

    /// The organiser's family lives in their private database; everyone else's in their shared one.
    enum Side {
        case organiser
        case participant(CKRecordZone.ID)
    }

    private let zone: SealedZoneCloudKit
    private let isOrganiser: Bool
    var container: CKContainer { zone.container }
    private var database: CKDatabase { zone.database }
    private var zoneID: CKRecordZone.ID { zone.zoneID }

    fileprivate init(side: Side) {
        let container = CKContainer(identifier: Self.containerIdentifier)
        switch side {
        case .organiser:
            zone = SealedZoneCloudKit(kind: .family, container: container, database: container.privateCloudDatabase,
                                      zoneID: CKRecordZone.ID(zoneName: Self.zoneName, ownerName: CKCurrentUserDefaultName))
            isOrganiser = true
        case .participant(let zoneID):
            zone = SealedZoneCloudKit(kind: .family, container: container, database: container.sharedCloudDatabase, zoneID: zoneID)
            isOrganiser = false
        }
    }

    /// The only way to make one, but for the Mac's invite, which asks the same first (`FamilyInvite`): nothing while
    /// Family is off, or while the build has more than one device switched off (`MultiDevice`). It makes a container, so
    /// call it when something is about to be asked of iCloud, and never from a view's body.
    static func make(policy: AccessPolicy, side: Side) -> FamilyCloudKitTransport? {
        guard MultiDevice.allows(.family, switchedOn: policy.allows(.read, on: .family)) else { return nil }
        return FamilyCloudKitTransport(side: side)
    }

    /// The transport for the family this phone is in: the organiser's own zone, or the one the
    /// invite opened in a member's shared database.
    static func make(policy: AccessPolicy, for state: FamilyState) -> FamilyCloudKitTransport? {
        if let zone = state.zone {
            return make(policy: policy, side: .participant(CKRecordZone.ID(zoneName: zone.zoneName, ownerName: zone.ownerName)))
        }
        return state.isOrganiser ? make(policy: policy, side: .organiser) : nil
    }

    // MARK: Making and joining the family

    /// Makes the organiser's zone, before the first sync, so the sync finds it there. A sign-in that has lapsed, and
    /// anything else the person can put right, is thrown as the `FamilyInviteTrouble` that says how.
    func makeZone() async throws {
        guard isOrganiser else { throw FamilyTransportError.familyEnded }
        do {
            try await TimeLimit.within(Self.inviteLimit) {
                if let trouble = await ICloudStanding.now(in: self.container).trouble { throw trouble }
                try await self.saveZone()
            }
        } catch {
            let trouble = FamilyInviteTrouble(error).given(await ICloudStanding.now(in: container))
            if trouble.isAboutTheInvite { throw zone.mapped(error) }
            throw trouble
        }
    }

    /// The zone, with iCloud's own error if it isn't saved.
    private func saveZone() async throws {
        let made = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])
        if case .failure(let error)? = made.saveResults[zoneID] { throw error }
    }

    /// How long someone who tapped Invite, or Start a family, is kept waiting. CloudKit's own requests can wait for days.
    static let inviteLimit = Duration.seconds(25)

    /// The organiser's zone and its share, made when they tap Invite, or the share made last time, always with its link.
    /// No one may join by the link alone: the share's public permission is none, so only the people
    /// invited are added. Throws a `FamilyInviteTrouble` and nothing else, once the time is up at the latest.
    func prepareShare() async throws -> CKShare {
        do {
            return try await TimeLimit.within(Self.inviteLimit) { ReadyShare(share: try await self.findOrMakeShare()) }.share
        } catch {
            print("Inglenook family: the invite wasn't made ready, \(error)")
            throw FamilyInviteTrouble(error).given(await ICloudStanding.now(in: container))
        }
    }

    private func findOrMakeShare() async throws -> CKShare {
        guard isOrganiser else { throw FamilyInviteTrouble.spaceGone }
        // First, since a request made while the sign-in has lapsed may get no answer.
        if let trouble = await ICloudStanding.now(in: container).trouble { throw trouble }
        // Looked for first, and the zone saved only when it isn't there: saving a zone again once it is shared
        // is refused ("Zone PCS oplock failed"), and iOS then has no link to give (29 Dec 2026).
        do {
            if let existing = try await savedShare() { return existing }
        } catch let error as CKError where error.code == .unknownItem {
            // The zone is there and has never been shared.
        } catch let error as CKError where error.code == .zoneNotFound {
            try await saveZone()
        }
        let share = CKShare(recordZoneID: zoneID)
        share.publicPermission = .none
        share[CKShare.SystemFieldKey.title] = "Inglenook family" as CKRecordValue
        let results = try await database.modifyRecords(saving: [share], deleting: [], savePolicy: .ifServerRecordUnchanged)
        switch results.saveResults[share.recordID] {
        case .success(let saved)?:
            if let saved = saved as? CKShare, saved.url != nil { return saved }
        case .failure(let error)?:
            // Another of the organiser's devices made it meanwhile, and that one is as good.
            guard (error as? CKError)?.code == .serverRecordChanged else { throw error }
        case nil:
            throw FamilyInviteTrouble.other
        }
        guard let saved = try await savedShare() else { throw FamilyInviteTrouble.noLink }
        return saved
    }

    /// The zone's share as iCloud has it. The sheet opens empty on one with no link, so that is never handed over.
    private func savedShare() async throws -> CKShare? {
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
        guard let share = try await database.record(for: shareID) as? CKShare else { return nil }
        guard share.url != nil else { throw FamilyInviteTrouble.noLink }
        return share
    }

    /// What an invite link opens, for one that was pasted. Nil while Family is off or the build has more than one
    /// device switched off: then no container is made and nothing is asked.
    static func lookUp(_ link: URL, policy: AccessPolicy) async throws -> CKShare.Metadata? {
        guard MultiDevice.allows(.family, switchedOn: policy.allows(.read, on: .family)) else { return nil }
        do { return try await CKContainer(identifier: containerIdentifier).shareMetadata(for: link) } catch { throw invited(error) }
    }

    /// Why an invite couldn't be read or accepted. The rest is as any sync's.
    private static func invited(_ error: Error) -> Error {
        guard let error = error as? CKError else { return error }
        switch error.code {
        case .unknownItem, .permissionFailure, .zoneNotFound, .userDeletedZone: return FamilyReplicaError.refused(FamilyInviteLink.notForYou)
        case .participantMayNeedVerification: return FamilyTransportError.needsVerification
        case .notAuthenticated: return FamilyReplicaError.refused("Sign in to iCloud in the Settings app first, then try the link again.")
        case .accountTemporarilyUnavailable: return FamilyInviteTrouble.signInAgain
        case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy: return FamilyTransportError.offline
        default: return error
        }
    }

    /// Accepts the share the other adult tapped, and returns the zone their phone syncs and their
    /// account's reference. Nil while Family is off or the build has more than one device switched
    /// off: then no container is made and nothing is accepted.
    static func accept(_ metadata: CKShare.Metadata, policy: AccessPolicy) async throws -> (zone: FamilyZone, account: String)? {
        guard MultiDevice.allows(.family, switchedOn: policy.allows(.read, on: .family)) else { return nil }
        // An invite for another app's container is not a family invite.
        guard metadata.containerIdentifier == containerIdentifier else { throw FamilyTransportError.familyEnded }
        let container = CKContainer(identifier: containerIdentifier)
        do {
            let share = try await container.accept(metadata)
            let zoneID = share.recordID.zoneID
            let account = try await container.userRecordID().recordName
            return (FamilyZone(zoneName: zoneID.zoneName, ownerName: zoneID.ownerName), account)
        } catch { throw invited(error) }
    }

    // MARK: FamilyTransport, through the sealed zone

    func fetchChanges(since token: Data?) async throws -> FamilyChanges { try await zone.fetchChanges(since: token) }
    func save(_ record: FamilyCloudRecord) async throws -> FamilyCloudRecord { try await zone.save(record) }
    func delete(recordNamed name: String) async throws { try await zone.delete(recordNamed: name) }
    func accountReference() async throws -> String { try await zone.accountReference() }

    /// Who is on the share, read from the share itself. Who comes off it is decided in
    /// `FamilyShareRules`. With no share yet, only the owner.
    func participants() async throws -> [FamilyParticipant] {
        guard let share = try await currentShare() else { return [FamilyParticipant(account: nil, standing: .owner)] }
        return share.participants.compactMap(Self.participant)
    }

    func removeParticipants(_ accounts: Set<String>) async throws {
        guard !accounts.isEmpty, let share = try await currentShare() else { return }
        let leaving = share.participants.filter { participant in
            guard participant.role != .owner, let account = participant.userIdentity.userRecordID?.recordName else { return false }
            return accounts.contains(account)
        }
        guard !leaving.isEmpty else { return }
        for participant in leaving { share.removeParticipant(participant) }
        do {
            let results = try await database.modifyRecords(saving: [share], deleting: [], savePolicy: .ifServerRecordUnchanged)
            // A record can fail while the request succeeds, so its own result is what counts.
            switch results.saveResults[share.recordID] {
            case .success?: return
            case .failure(let error)?: throw error
            case nil: throw FamilyTransportError.offline
            }
        } catch {
            throw zone.mapped(error)
        }
    }

    /// The zone's share, or nil when nobody has been invited yet.
    private func currentShare() async throws -> CKShare? {
        guard isOrganiser else { throw FamilyTransportError.offline }
        do {
            let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
            guard let share = try await database.record(for: shareID) as? CKShare else { throw FamilyTransportError.offline }
            return share
        } catch let error as CKError where error.code == .unknownItem {
            return nil
        } catch {
            throw zone.mapped(error)
        }
    }

    /// Nil for someone already off the share.
    private static func participant(_ participant: CKShare.Participant) -> FamilyParticipant? {
        let account = participant.userIdentity.userRecordID?.recordName
        if participant.role == .owner { return FamilyParticipant(account: account, standing: .owner) }
        switch participant.acceptanceStatus {
        case .accepted: return FamilyParticipant(account: account, standing: .joined)
        case .removed: return nil
        default: return FamilyParticipant(account: account, standing: .invited)
        }
    }

    /// The family's chat, in this account's own subscriptions.
    static let chatNoticeID = "inglenook.family.chat"

    /// Asks iCloud to wake this account's phones when a phone in the family rings the chat's bell (`FamilyReplica.chatBell`),
    /// or to stop. The push has no words in it at all: this phone puts up fixed ones itself, and only when its briefing
    /// level and quiet hours let it (`FamilyChatNotifier`), which iCloud can't know. iCloud learns that this account wants
    /// to be told, and nothing about the chat.
    func setChatNotice(_ on: Bool) async throws {
        do {
            guard on else {
                _ = try await database.modifySubscriptions(saving: [], deleting: [Self.chatNoticeID])
                return
            }
            let subscription = CKDatabaseSubscription(subscriptionID: Self.chatNoticeID)
            subscription.recordType = FamilyCloudRecord.RecordType.chatBell.rawValue
            let info = CKSubscription.NotificationInfo()
            info.shouldSendContentAvailable = true
            subscription.notificationInfo = info
            let results = try await database.modifySubscriptions(saving: [subscription], deleting: [])
            if case .failure(let error)? = results.saveResults[Self.chatNoticeID] { throw error }
        } catch {
            throw zone.mapped(error)
        }
    }

    /// A participant deleting the shared zone takes them off the share.
    func leave() async throws {
        do { _ = try await database.modifyRecordZones(saving: [], deleting: [zoneID]) } catch { throw zone.mapped(error) }
    }

    /// The organiser deleting the zone ends the family for everyone.
    func stop() async throws {
        guard isOrganiser else { throw FamilyTransportError.familyEnded }
        do { _ = try await database.modifyRecordZones(saving: [], deleting: [zoneID]) } catch { throw zone.mapped(error) }
    }
}

/// What the Invite button hands to the share sheet: iOS and macOS make the share when the organiser
/// picks how to send it, by Messages or Mail. Only the people they send it to can join.
#if os(macOS)
struct FamilyInvite: Transferable, Sendable {
    /// Made once the organiser picks how to send it. The button is there before that, whenever `AppModel.mayInviteToFamily`
    /// says so, and showing it makes no container.
    private var transport: FamilyCloudKitTransport { FamilyCloudKitTransport(side: .organiser) }

    static var transferRepresentation: some TransferRepresentation {
        CKShareTransferRepresentation { invite in
            .prepareShare(container: invite.transport.container,
                          allowedSharingOptions: CKAllowedSharingOptions(allowedParticipantPermissionOptions: .readWrite,
                                                                         allowedParticipantAccessOptions: .specifiedRecipientsOnly)) {
                try await invite.transport.prepareShare()
            }
        }
    }
}
#else
/// The invite on an iPhone or iPad: the share, ready, for iOS's own sheet to add people to (`FamilyShareSheet`).
/// It is made before the sheet opens. A `ShareLink` that made it as it opened said "A link couldn't be created".
struct FamilyInvite: Identifiable {
    let share: CKShare
    let container: CKContainer
    var id: String { share.recordID.recordName }
}
#endif
#endif
