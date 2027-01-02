import Foundation
import Testing
@testable import InglenookCore
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// Capture's sealed inbox, between the share extension and the app (rule 10). The letters are invented.
@Suite("Capture inbox")
struct CaptureInboxTests {
    // Files are dated by the file system, so the tests run at the real time.
    static let now = Date()
    static let letter = "Year 4 trip to the Science Museum, Thursday 15 January, coaches leave 08:45"

    static func item(_ text: String = letter, link: String? = nil, at date: Date = now) -> CaptureInbox.Item {
        CaptureInbox.Item.make(kind: .image, text: text, link: link, sharedAt: date)!
    }

    /// A folder of its own for each test, with Capture switched on.
    static func folder(on: Bool = true) throws -> (CaptureInboxFolder, Curve25519.KeyAgreement.PrivateKey) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("capture-inbox-\(UUID().uuidString)")
        let folder = CaptureInboxFolder(root: root)
        let key = CaptureInbox.newPrivateKey()
        if on { try folder.publish(key.publicKey) }
        return (folder, key)
    }

    // MARK: Sealing

    @Test func roundTrip() throws {
        let key = CaptureInbox.newPrivateKey()
        let item = Self.item(link: "https://example.org/trip")
        let sealed = try CaptureInbox.seal(item, to: key.publicKey)
        #expect(try CaptureInbox.open(sealed, with: key) == item)
    }

    @Test func sealedBytesHoldNoPlainText() throws {
        let key = CaptureInbox.newPrivateKey()
        let sealed = try CaptureInbox.seal(Self.item(), to: key.publicKey)
        #expect(sealed.range(of: Data("Science Museum".utf8)) == nil)
    }

    @Test func wrongKeyFails() throws {
        let sealed = try CaptureInbox.seal(Self.item(), to: CaptureInbox.newPrivateKey().publicKey)
        #expect(throws: (any Error).self) { try CaptureInbox.open(sealed, with: CaptureInbox.newPrivateKey()) }
    }

    @Test func aChangedByteFails() throws {
        let key = CaptureInbox.newPrivateKey()
        var sealed = try CaptureInbox.seal(Self.item(), to: key.publicKey)
        sealed[sealed.count - 3] ^= 0x01
        #expect(throws: (any Error).self) { try CaptureInbox.open(sealed, with: key) }
        #expect(throws: (any Error).self) { try CaptureInbox.open(Data("ICI1".utf8), with: key) }
    }

    /// The extension holds only the public key. Each seal uses a new ephemeral key it never keeps,
    /// so two seals of the same item differ, and no key the extension could make opens either.
    @Test func theExtensionCannotReopenItsOwnFile() throws {
        let (folder, appKey) = try Self.folder()
        #expect(folder.put(Self.item(), now: Self.now) == nil)
        let file = try #require(folder.waiting().first)
        let sealed = try Data(contentsOf: file.url)

        // Everything the extension has: the published public key, and any key it makes itself.
        let published = try #require(folder.publicKey())
        #expect(published.rawRepresentation == appKey.publicKey.rawRepresentation)
        for _ in 0..<5 {
            #expect(throws: (any Error).self) { try CaptureInbox.open(sealed, with: CaptureInbox.newPrivateKey()) }
        }
        let again = try CaptureInbox.seal(Self.item(), to: published)
        let first = try CaptureInbox.seal(Self.item(), to: published)
        #expect(again != first)
        #expect(again.prefix(36) != first.prefix(36), "each seal has its own encapsulated key")
        // Only the vault's private key opens it.
        #expect(try CaptureInbox.open(sealed, with: appKey).text == Self.letter)
    }

    // MARK: Expiry

    @Test func expiryIsAPureFunctionOfTimes() {
        let created = Self.now
        #expect(!CaptureInbox.isExpired(created: created, now: created))
        #expect(!CaptureInbox.isExpired(created: created, now: created.addingTimeInterval(71 * 3600 + 59 * 60)))
        #expect(CaptureInbox.isExpired(created: created, now: created.addingTimeInterval(72 * 3600)))
        #expect(CaptureInbox.isExpired(created: created, now: created.addingTimeInterval(73 * 3600)))
        // A file from a clock set well ahead isn't trusted to wait.
        #expect(!CaptureInbox.isExpired(created: created.addingTimeInterval(10 * 60), now: created))
        #expect(CaptureInbox.isExpired(created: created.addingTimeInterval(2 * 3600), now: created))
    }

    @Test func expiredFilesAreDeletedWithoutAKey() throws {
        let (folder, key) = try Self.folder()
        #expect(folder.put(Self.item("Old: return the slip by Friday 9 January"), now: Self.now) == nil)
        let old = try #require(folder.waiting().first)
        let longAgo = Self.now.addingTimeInterval(-73 * 3600)
        #if canImport(Darwin)
        try FileManager.default.setAttributes([.creationDate: longAgo, .modificationDate: longAgo], ofItemAtPath: old.url.path)
        #else
        try FileManager.default.setAttributes([.modificationDate: longAgo], ofItemAtPath: old.url.path)
        #endif
        #expect(folder.put(Self.item(), now: Self.now) == nil)
        #expect(folder.waiting().count == 1, "the extension swept the old one as it ran")

        // Left 73 hours, the new one goes too, unread.
        #expect(folder.deleteExpired(now: Self.now.addingTimeInterval(73 * 3600)) == 1)
        #expect(folder.waiting().isEmpty)
        #expect(folder.drain(with: key, now: Self.now.addingTimeInterval(73 * 3600)).isEmpty)
    }

    // MARK: Caps

    /// Shares that together are more than Capture reads at once: what doesn't fit stays sealed for next time.
    @Test func whatDoesNotFitWaitsRatherThanBeingLost() throws {
        let (folder, key) = try Self.folder()
        let long = String(repeating: "a letter from school ", count: 700)
        for index in 0..<3 { #expect(folder.put(Self.item("\(index) " + long), now: Self.now) == nil) }
        var read = 0
        for _ in 0..<3 {
            let items = folder.drain(with: key, now: Self.now)
            #expect(items.count == 1)
            #expect((CaptureInbox.handoverText(items)?.count ?? 0) > 14_000)
            read += items.count
        }
        #expect(read == 3 && folder.waiting().isEmpty)
    }

    @Test func atMostTenItemsWait() throws {
        let (folder, key) = try Self.folder()
        for index in 0..<CaptureInbox.maxItems {
            #expect(folder.put(Self.item("Item \(index), Friday 9 January"), now: Self.now) == nil)
        }
        #expect(CaptureInbox.maxItems == 10)
        #expect(folder.put(Self.item(), now: Self.now) == .full)
        #expect(folder.waiting().count == 10)
        #expect(folder.drain(with: key, now: Self.now).count == 10)
        #expect(folder.put(Self.item(), now: Self.now) == nil)
    }

    @Test func textIsCutTo20000Characters() throws {
        #expect(CaptureInbox.maxCharacters == 20_000)
        #expect(CaptureInbox.maxCharacters == CaptureReader.maxCharacters)
        let long = String(repeating: "a", count: 25_000)
        let item = try #require(CaptureInbox.Item.make(kind: .text, text: long, link: nil, sharedAt: Self.now))
        #expect(item.text.count == 20_000)
        #expect(CaptureInbox.Item.make(kind: .text, text: "  \n", link: nil, sharedAt: Self.now) == nil)
        let handover = CaptureInbox.handoverText([item, item]) ?? ""
        #expect(handover.count == 20_000)
    }

    @Test func refusesWhenCaptureIsOffOrNothingWasRead() throws {
        let (off, _) = try Self.folder(on: false)
        #expect(off.put(Self.item(), now: Self.now) == .captureOff)
        #expect(off.waiting().isEmpty)
        let (on, _) = try Self.folder()
        #expect(on.put(nil, now: Self.now) == .empty)
        #expect(on.waiting().isEmpty)
    }

    // MARK: Draining and switching off

    @Test func drainingOpensEachAndEmptiesTheInbox() throws {
        let (folder, key) = try Self.folder()
        #expect(folder.put(Self.item("Return the consent slip by Friday 9 January", at: Self.now), now: Self.now) == nil)
        #expect(folder.put(Self.item(Self.letter, at: Self.now.addingTimeInterval(60)), now: Self.now) == nil)
        let items = folder.drain(with: key, now: Self.now.addingTimeInterval(120))
        #expect(items.map(\.text) == ["Return the consent slip by Friday 9 January", Self.letter])
        #expect(folder.waiting().isEmpty)
        #expect(folder.drain(with: key, now: Self.now).isEmpty)
    }

    @Test func aFileForAnOldKeyIsDeletedUnread() throws {
        let (folder, _) = try Self.folder()
        #expect(folder.put(Self.item(), now: Self.now) == nil)
        #expect(folder.drain(with: CaptureInbox.newPrivateKey(), now: Self.now).isEmpty)
        #expect(folder.waiting().isEmpty)
    }

    @Test func switchingOffErasesTheKeyAndTheInbox() throws {
        let (folder, _) = try Self.folder()
        #expect(folder.put(Self.item(), now: Self.now) == nil)
        folder.erase()
        #expect(folder.publicKey() == nil)
        #expect(folder.waiting().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: folder.inboxURL.path))
        #expect(folder.put(Self.item(), now: Self.now) == .captureOff)
    }

    @Test func handoverPutsEachLinkOnItsOwnLine() {
        let link = "https://example.org/fair"
        let later = CaptureInbox.Item.make(kind: .link, text: "Summer fair", link: link, sharedAt: Self.now.addingTimeInterval(5))!
        let earlier = Self.item("Sports day, Wednesday 1 July")
        let text = CaptureInbox.handoverText([later, earlier])
        #expect(text == "Sports day, Wednesday 1 July\n\nSummer fair\n\(link)")
        #expect(CaptureReader.links(in: text ?? "") == [link])
        #expect(CaptureInbox.handoverText([]) == nil)
    }

    // MARK: The vault

    @Test func theVaultKeepsThePrivateKeyAndOpensOlderFiles() throws {
        var vault = Vault()
        #expect(vault.captureInboxKey == nil)
        let key = CaptureInbox.newPrivateKey()
        vault.captureInboxKey = key.rawRepresentation
        let decoded = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(decoded.captureInboxKey == key.rawRepresentation)
        let older = try JSONDecoder().decode(Vault.self, from: Data("{}".utf8))
        #expect(older.captureInboxKey == nil)
    }

    // MARK: The extension's code

    /// The share extension is compiled from these files alone. None may reach the vault, the brain,
    /// the network or InglenookCore (rule 10, and the plan's section 5).
    @Test func theExtensionReachesNoVaultBrainOrNetwork() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let folder = repo.appendingPathComponent("ShareExtension")
        let own = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        #expect(!own.isEmpty)
        let shared = ["Shared/Capture/CaptureImageText.swift", "Shared/Capture/ShareSheetView.swift",
                      "Shared/Capture/CaptureInboxLocation.swift", "Sources/InglenookCore/Capture/CaptureInbox.swift"]
            .map { repo.appendingPathComponent($0) }
        let forbidden = ["import InglenookCore", "URLSession", "GuardedHTTP", "NetworkGuard", "VaultStore", "KeyVault",
                         "Vault(", "Brain", "LAContext", "SecItem", "import Network", "openURL", "LPMetadataProvider"]
        for file in own + shared {
            let source = try String(contentsOf: file, encoding: .utf8)
            for word in forbidden {
                #expect(!source.contains(word), "\(file.lastPathComponent) mentions \(word)")
            }
        }
    }
}
