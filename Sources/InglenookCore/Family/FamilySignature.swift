import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// Who wrote it. Every family device holds the family key, so sealing alone proves only that *someone* in the family wrote
// a record. Each record is signed as well, by the device that wrote it, so no phone can write in another's name.
//
// - The signing key is worked out from the device's own private key, so there is nothing more to keep or lose.
// - Its public half goes in the device's record in the zone, its join request and its member's record. Both of a device's
//   public keys go into the safety code, so neither can be swapped for another between two phones.
// - A record written by a device that has since left can't be checked by a phone that joins later. Whoever seals it again
//   after that vouches for it with a signature of their own, which counts only for a device that is no longer in the
//   family. So a phone can't vouch for words as another's while that one is here to sign for itself.
// - A record with no signature, or a wrong one, is never taken in, and this phone's own copy goes over it.

extension FamilyDeviceKey {
    static let signingInfo = Data("inglenook-family-signing-v1".utf8)

    /// Worked out from the private key each time, and never kept.
    private func signingKey() throws -> Curve25519.Signing.PrivateKey {
        let seed = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: rawRepresentation), info: Self.signingInfo, outputByteCount: 32)
        do { return try Curve25519.Signing.PrivateKey(rawRepresentation: seed.withUnsafeBytes { Data($0) }) } catch { throw FamilyCryptoError.badKey }
    }

    /// The public half, 32 bytes, for the others to check this device's records against.
    public var signingPublicKey: Data { (try? signingKey().publicKey.rawRepresentation) ?? Data() }

    func sign(_ message: Data) throws -> Data { try signingKey().signature(for: message) }
}

enum FamilyIdentity {
    /// What the safety code is worked out from: one value for both of a device's public keys.
    static func of(publicKey: Data, signingKey: Data?) -> Data {
        var input = Data("inglenook-family-identity-v1".utf8)
        for key in [publicKey, signingKey ?? Data()] {
            input.append(contentsOf: FamilyKey.bigEndian(UInt32(key.count)))
            input.append(key)
        }
        return Data(SHA256.hash(data: input))
    }

    static func all(_ publicKeys: [UUID: Data], signing: [UUID: Data]) -> [Data] {
        publicKeys.map { of(publicKey: $0.value, signingKey: signing[$0.key]) }
    }
}

/// A record's bytes with who signed them: a version (1 byte), the signer's id (16), the signature (64), then the record.
struct FamilySignedRecord: Sendable, Hashable {
    static let version: UInt8 = 1
    static let signatureLength = 64
    static let headerLength = 1 + 16 + signatureLength

    enum Problem: Error { case unsigned, newer }

    var signer: UUID
    var signature: Data
    var record: Data

    init(signer: UUID, signature: Data, record: Data) {
        self.signer = signer
        self.signature = signature
        self.record = record
    }

    /// Signs a record as this device. The record's name is in what is signed, so it can't be passed off as another.
    init(_ record: Data, named name: String, by key: FamilyDeviceKey, deviceID: UUID) throws {
        self.init(signer: deviceID, signature: try key.sign(Self.message(record, named: name, signer: deviceID)), record: record)
    }

    init(reading bytes: Data) throws {
        let bytes = Data(bytes)
        guard let first = bytes.first, first != UInt8(ascii: "{"), bytes.count > Self.headerLength || first != Self.version else { throw Problem.unsigned }
        guard first == Self.version else { throw Problem.newer }
        let id = [UInt8](bytes[1..<17])
        signer = UUID(uuid: (id[0], id[1], id[2], id[3], id[4], id[5], id[6], id[7], id[8], id[9], id[10], id[11], id[12], id[13], id[14], id[15]))
        signature = Data(bytes[17..<Self.headerLength])
        record = Data(bytes[Self.headerLength...])
    }

    var encoded: Data {
        var data = Data([Self.version])
        withUnsafeBytes(of: signer.uuid) { data.append(contentsOf: $0) }
        data.append(signature)
        data.append(record)
        return data
    }

    func isSigned(named name: String, with publicKey: Data) -> Bool {
        guard let key = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey) else { return false }
        return key.isValidSignature(signature, for: Self.message(record, named: name, signer: signer))
    }

    /// The label, the signer, the record's name with its length, then its bytes. Not the epoch: a record sealed again under a
    /// new key keeps its writer's signature.
    private static func message(_ record: Data, named name: String, signer: UUID) -> Data {
        var data = Data("inglenook-family-record-v1".utf8)
        withUnsafeBytes(of: signer.uuid) { data.append(contentsOf: $0) }
        let name = Data(name.utf8)
        data.append(contentsOf: FamilyKey.bigEndian(UInt32(name.count)))
        data.append(name)
        data.append(record)
        return data
    }
}

/// Who signed the copy a phone holds, kept so the same signature goes with it when it is sealed again.
struct FamilySignatureKept: Codable, Sendable, Hashable {
    var signer: UUID
    var signature: Data
    /// The bytes that were signed, only where writing the record again wouldn't give the same ones: a newer version may
    /// have put in more than this one reads.
    var bytes: Data?

    init(_ signed: FamilySignedRecord, of record: FamilyRecord) {
        signer = signed.signer
        signature = signed.signature
        bytes = (try? record.encoded()) == signed.record ? nil : signed.record
    }
}

extension FamilyReplica {
    enum Signed {
        /// It is from the device it says it is, or vouched for by one still here.
        case good
        /// Its signer isn't known yet: their member record may still be on its way.
        case wait
        case forged
    }

    /// Every signing key this phone has for devices in the family, with its own.
    func signingKey(of device: UUID) -> Data? { device == deviceID ? try? deviceKey().signingPublicKey : signers[device] }

    /// Learns a device's signing key the first time it is told one. It never changes after: a device that needs another is
    /// another device.
    mutating func learnSigners() {
        for member in members {
            for device in member.devices {
                if let key = device.signingKey, signers[device.id] == nil { signers[device.id] = key }
            }
        }
    }

    /// Whether to believe who a record says wrote it.
    func check(_ signed: FamilySignedRecord, _ record: FamilyRecord) -> Signed {
        guard let key = signingKey(of: signed.signer) else { return .wait }
        guard signed.isSigned(named: record.name, with: key) else { return .forged }
        guard signed.signer == record.deviceID else {
            // A phone never vouches for one that can sign for itself, nor for this one.
            if record.deviceID == deviceID { return .forged }
            let isHere = (seenSelf ? liveDeviceKeys : zoneDeviceKeys)[record.deviceID] != nil
            let mayVouch = liveDeviceKeys[signed.signer] != nil || trusted[signed.signer] != nil || signed.signer == deviceID
            return !isHere && mayVouch ? .good : .wait
        }
        // Nor does one say another person wrote it. A setting is the one thing put back in the name of whoever set it (`keepSetting`).
        if case .familySetting? = record.item { return .good }
        if let author = record.author, let owner = members.first(where: { $0.devices.contains { $0.id == signed.signer } }), owner.id != author { return .forged }
        return .good
    }

    /// The record to seal: with its writer's own signature, or this phone's own word where that is no longer there to check.
    func signed(_ entry: Entry) throws -> Data {
        let bytes = try entry.record.encoded(), name = entry.record.name
        if entry.record.deviceID != deviceID, let kept = entry.signature {
            let theirs = FamilySignedRecord(signer: kept.signer, signature: kept.signature, record: kept.bytes ?? bytes)
            // Someone who joins later has only the keys of those still here.
            if let key = signingKey(of: kept.signer), liveDeviceKeys[kept.signer] != nil, theirs.isSigned(named: name, with: key) { return theirs.encoded }
        }
        return try FamilySignedRecord(bytes, named: name, by: deviceKey(), deviceID: deviceID).encoded
    }

    /// A record nobody in the family signed isn't taken in. The copy here, if there is one, goes over it.
    /// - Parameter incoming: what it said. This phone's own words go above its counter, so they win on a phone that took it in.
    mutating func refuseForged(_ record: FamilyCloudRecord, incoming: FamilyRecord? = nil) {
        held[record.name] = nil
        guard let local = entries[record.name]?.record else { return }
        if let incoming, local.deviceID == deviceID, incoming.counter >= local.counter, incoming.counter < FamilyRecord.maxCounter {
            entries[record.name]?.record.counter = incoming.counter + 1
        }
        entries[record.name]?.serverTag = record.tag
        entries[record.name]?.pending = true
    }
}
