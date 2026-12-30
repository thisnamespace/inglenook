import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// One thing that came of a job while Inglenook was locked. Each is sealed as it comes and opened after Face ID, in the
/// order they came.
public enum AwayPiece: Codable, Sendable, Equatable {
    /// A send's line, for the Sent log, written before it goes as every line is (rule 1).
    case sent(EgressRecord)
    /// How a send ended. No outcome: the network guard stopped it, so nothing went.
    case ended(UUID, outcome: SendOutcome?, bytes: Int?, searches: [String]?)
    /// A request for a page or a picture, which share a line for each site (`Vault.countPictureFetch`).
    case fetched(run: UUID, host: String, purpose: String, send: UUID, bytes: Int, at: Date)
    /// Web searches to count against the day's.
    case searched(Int, at: Date)
    /// A picture found for a collection, small and drawn again on this device.
    case picture(ItemPicture, jpeg: Data)
    /// What was found, or why it stopped.
    case result(AwayResult)
}

/// Seals what a job finds while Inglenook is locked to the public half of `KeptAway.key`, whose private half is in the
/// vault. HPKE base mode as in Capture's inbox (`CaptureInbox`), with an info string of its own.
public enum AwaySeal {
    static let info = Data("inglenook.away.v1".utf8)
    /// For a statement's lines, sealed to the money lock's key and not the vault's.
    static let moneyInfo = Data("inglenook.away-money.v1".utf8)

    public static func newPrivateKey() -> Curve25519.KeyAgreement.PrivateKey { Curve25519.KeyAgreement.PrivateKey() }

    public static func seal(_ piece: AwayPiece, to key: Curve25519.KeyAgreement.PublicKey) throws -> Data {
        try CaptureInbox.seal(plain: JSONEncoder().encode(piece), to: key, info: info)
    }

    public static func open(_ data: Data, with key: Curve25519.KeyAgreement.PrivateKey) throws -> AwayPiece {
        try JSONDecoder().decode(AwayPiece.self, from: CaptureInbox.open(sealed: data, with: key, info: info))
    }

    /// Those that open, in order. One that doesn't is left out and the rest are kept.
    public static func open(_ all: [Data], with key: Data?) -> [AwayPiece] {
        guard let raw = key, let opener = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: raw) else { return [] }
        return all.compactMap { try? open($0, with: opener) }
    }
}

extension MoneyLock {
    /// Statements read, so that only the locked file can open them.
    /// - Parameter key: `paymentsKey`, taken while money was open.
    public static func sealing(_ statements: [Statement], to key: Data) throws -> Data {
        let lock = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: key)
        return try CaptureInbox.seal(plain: JSONEncoder().encode(statements), to: lock, info: AwaySeal.moneyInfo)
    }
}

extension MoneyStore {
    /// Statements that waited for money to be opened. Nil when this isn't the lock they were sealed to.
    public func statements(sealed: Data) -> [Statement]? {
        guard let raw = paymentsKey, let key = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: raw),
              let plain = try? CaptureInbox.open(sealed: sealed, with: key, info: AwaySeal.moneyInfo) else { return nil }
        return try? JSONDecoder().decode([Statement].self, from: plain)
    }
}
