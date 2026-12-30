#if canImport(CloudKit)
import CloudKit
import Foundation
import InglenookCore

// What iCloud says when the family's invite can't be made ready, matched to the words for it (`FamilyInviteTrouble`).

extension FamilyInviteTrouble {
    init(_ error: Error) {
        switch error {
        case let trouble as FamilyInviteTrouble: self = trouble
        case is TookTooLong: self = .tookTooLong
        case FamilyTransportError.offline: self = .offline
        case FamilyTransportError.familyEnded: self = .spaceGone
        case FamilyTransportError.needsVerification: self = .needsVerification
        case let error as CKError: self.init(iCloud: error)
        default: self = .other
        }
    }

    private init(iCloud error: CKError) {
        switch error.code {
        // The account is there and its sign-in isn't, or there is none: `ICloudStanding` tells them apart.
        case .notAuthenticated, .accountTemporarilyUnavailable: self = .signInAgain
        case .participantMayNeedVerification: self = .needsVerification
        case .managedAccountRestricted: self = .restricted
        case .networkUnavailable, .networkFailure: self = .offline
        case .serviceUnavailable, .requestRateLimited, .zoneBusy, .serverResponseLost: self = .busy
        case .quotaExceeded: self = .storageFull
        case .incompatibleVersion: self = .needsUpdate
        case .permissionFailure, .badContainer, .missingEntitlement, .badDatabase: self = .notAllowed
        case .zoneNotFound, .userDeletedZone: self = .spaceGone
        case .partialFailure:
            // One record or zone of several failed, and its own error says why.
            let inner = (error.partialErrorsByItemID ?? [:]).values.compactMap { $0 as? CKError }
            if let why = inner.first(where: { $0.code != .batchRequestFailed && $0.code != .partialFailure }) {
                self.init(iCloud: why)
            } else {
                self = .other
            }
        default: self = .other
        }
    }
}

extension ICloudStanding {
    /// Asks iOS how the Apple Account stands. Unknown when it doesn't say within a few seconds.
    static func now(in container: CKContainer) async -> ICloudStanding {
        let status = try? await TimeLimit.within(.seconds(5)) { try await container.accountStatus() }
        switch status {
        case .available: return .ready
        case .temporarilyUnavailable: return .signInAgain
        case .noAccount: return .signedOut
        case .restricted: return .restricted
        default: return .unknown
        }
    }
}

/// The share on its way between tasks. Only one of them ever holds it.
struct ReadyShare: @unchecked Sendable {
    let share: CKShare
}
#endif
