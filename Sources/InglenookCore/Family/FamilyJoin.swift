import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// Joining (docs/plans/family.md, step 5.4). The organiser taps Invite, and iOS sends the share's link
// by Messages or Mail. The other adult taps it, which adds their iCloud account to the share. Then:
//
// 1. Their phone reads the public keys of the devices already in the family (`DeviceKey` records)
//    and writes a `JoinRequest`: its own public key, with its owner's name and device name sealed
//    to each of those devices, so Apple sees no names.
// 2. Both phones show the safety code, worked out from every approved device's key and the new one.
//    The two people compare it in person or on FaceTime, and one types its last ten digits.
// 3. Any approved device approves (Michael's decision 4). It adds the member, wraps the family key
//    for the new device, and lists the new device's key. The new phone opens the wrapped key only if
//    a device it compared the code with made it.
//
// A child is never part of this: they have no device, and are added by an adult.

/// A device's public key, listed in the zone so a joining phone can work out the safety code.
/// Holds no name.
public struct FamilyDeviceKeyRecord: Codable, Sendable, Hashable {
    public var deviceID: UUID
    public var publicKey: Data
    public var signingKey: Data?

    public init(deviceID: UUID, publicKey: Data, signingKey: Data? = nil) {
        self.deviceID = deviceID
        self.publicKey = publicKey
        self.signingKey = signingKey
    }

    public static func recordName(_ deviceID: UUID) -> String { "device.\(deviceID.uuidString)" }

    var cloudRecord: FamilyCloudRecord {
        FamilyCloudRecord(name: Self.recordName(deviceID), type: .deviceKey, payload: FamilyJSON.encode(self))
    }
}

/// Who is joining, sealed to each approved device.
public struct FamilyJoinDetails: Codable, Sendable, Hashable {
    public var memberName: String
    public var deviceName: String
    /// The account as the joining phone gives it. Never used to decide who comes off the share: that
    /// is the account iCloud says wrote the request (`FamilyShareRules`).
    public var accountReference: String?

    public init(memberName: String, deviceName: String, accountReference: String? = nil) {
        self.memberName = memberName
        self.deviceName = deviceName
        self.accountReference = accountReference
    }
}

/// A joining phone's request, as stored in the zone.
public struct FamilyJoinRequest: Codable, Sendable, Hashable {
    public struct Sealed: Codable, Sendable, Hashable {
        public var encapsulatedKey: Data
        public var ciphertext: Data
    }

    public var deviceID: UUID
    public var publicKey: Data
    public var signingKey: Data?
    /// The details, sealed to each approved device by its id.
    public var sealed: [UUID: Sealed]

    public static func recordName(_ deviceID: UUID) -> String { "join.\(deviceID.uuidString)" }

    static let info = Data("inglenook-family-join-v2".utf8)

    /// Seals the details to each approved device's public key with HPKE.
    static func make(deviceID: UUID, publicKey: Data, signingKey: Data? = nil, details: FamilyJoinDetails, to devices: [UUID: Data]) throws -> FamilyJoinRequest {
        let plain = FamilyJSON.encode(details)
        var sealed: [UUID: Sealed] = [:]
        for (id, key) in devices {
            let recipient: Curve25519.KeyAgreement.PublicKey
            do { recipient = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: key) } catch { throw FamilyCryptoError.badKey }
            var sender = try HPKE.Sender(recipientKey: recipient, ciphersuite: FamilyKey.wrapSuite, info: info)
            let ciphertext = try sender.seal(plain, authenticating: aad(deviceID: deviceID, publicKey: publicKey, signingKey: signingKey, recipient: id))
            sealed[id] = Sealed(encapsulatedKey: sender.encapsulatedKey, ciphertext: ciphertext)
        }
        return FamilyJoinRequest(deviceID: deviceID, publicKey: publicKey, signingKey: signingKey, sealed: sealed)
    }

    /// Opens the details sealed to this device, or nil if there are none for it.
    func open(with key: FamilyDeviceKey, as deviceID: UUID) -> FamilyJoinDetails? {
        guard let box = sealed[deviceID],
              var recipient = try? HPKE.Recipient(privateKey: key.privateKey, ciphersuite: FamilyKey.wrapSuite,
                                                  info: Self.info, encapsulatedKey: box.encapsulatedKey),
              let plain = try? recipient.open(box.ciphertext, authenticating: Self.aad(deviceID: self.deviceID, publicKey: publicKey, signingKey: signingKey, recipient: deviceID))
        else { return nil }
        return try? FamilyJSON.decoder.decode(FamilyJoinDetails.self, from: plain)
    }

    /// Binds the sealed names to this request's device and key, so they can't be moved to another.
    static func aad(deviceID: UUID, publicKey: Data, signingKey: Data?, recipient: UUID) -> Data {
        var data = info
        data.append(Data(deviceID.uuidString.utf8))
        data.append(FamilyIdentity.of(publicKey: publicKey, signingKey: signingKey))
        data.append(Data(recipient.uuidString.utf8))
        return data
    }

    var cloudRecord: FamilyCloudRecord {
        FamilyCloudRecord(name: Self.recordName(deviceID), type: .joinRequest, payload: FamilyJSON.encode(self))
    }
}

/// A request waiting on an approved phone: "Alex's iPhone wants to join".
public struct FamilyPendingJoin: Sendable, Hashable, Identifiable {
    public var deviceID: UUID
    public var publicKey: Data
    public var signingKey: Data?
    public var details: FamilyJoinDetails
    public var id: UUID { deviceID }

    /// "Alex's iPhone wants to join".
    public var title: String { "\(details.deviceName) wants to join" }
}

/// How an approved phone adds a joining device.
public enum FamilyApproval: Sendable, Hashable {
    /// A new adult, with this colour.
    case newAdult(FamilyColour)
    /// Another device of an adult already in the family, such as their iPad.
    case deviceOf(UUID)
}

/// The JSON the plain records use. Sorted keys, so the same record is the same bytes.
enum FamilyJSON {
    static func encode<T: Encodable>(_ value: T) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        encoder.dateEncodingStrategy = .secondsSince1970
        // These types always encode.
        return (try? encoder.encode(value)) ?? Data()
    }

    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }
}
