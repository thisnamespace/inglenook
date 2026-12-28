import Foundation
import InglenookCore

/// Reads and writes the sealed vault file, and the two that may sit beside it: the vault as it was the last
/// time it opened whole, and one put aside because this version couldn't read all of it. Which is opened, and
/// when each is written, is decided by `VaultOpening`. All three are sealed with the same key. The file is encrypted with AES-GCM by InglenookCore,
/// protected by iOS file protection on iPhone and iPad, and kept out of iCloud, computer and
/// Time Machine backups.
struct VaultStore {
    let fileURL: URL

    init(fileManager: FileManager = .default) {
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        fileURL = support.appendingPathComponent("Inglenook", isDirectory: true).appendingPathComponent("vault.sealed")
    }

    var exists: Bool { FileManager.default.fileExists(atPath: fileURL.path) }

    private var previousURL: URL { fileURL.deletingLastPathComponent().appendingPathComponent("vault.previous.sealed") }
    private var setAsideURL: URL { fileURL.deletingLastPathComponent().appendingPathComponent("vault.aside.sealed") }

    /// - Parameter unwritten: the vault as it was sealed at the last lock, when the disk refused it.
    func load(key: Data, unwritten: Data?) throws -> VaultOpening.Opened {
        func read(_ url: URL) throws -> Data? {
            FileManager.default.fileExists(atPath: url.path) ? try Data(contentsOf: url) : nil
        }
        let opened = try VaultOpening.open(.init(current: try read(fileURL), previous: try? read(previousURL),
                                                 setAside: try? read(setAsideURL), unwritten: unwritten), key: key)
        // Before anything can be saved over it. If it can't be put aside, Inglenook doesn't open it.
        if let aside = opened.putAside { try write(aside, to: setAsideURL) }
        // A spare copy that can't be written is no reason not to open.
        if let whole = opened.keepAsPrevious { try? write(whole, to: previousURL) }
        return opened
    }

    /// Deletes the copy put aside, once everything in it is back or the person says so.
    func dropSetAside() { try? FileManager.default.removeItem(at: setAsideURL) }

    func save(_ vault: Vault, key: Data) throws {
        try write(try VaultCrypto.seal(vault, key: key), to: fileURL)
    }

    private func write(_ sealed: Data, to url: URL) throws {
        let folder = fileURL.deletingLastPathComponent()
        #if os(iOS)
        let attributes: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.complete]
        #else
        let attributes: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        #endif
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: attributes)
        var excluded = URLResourceValues()
        excluded.isExcludedFromBackup = true
        var folderURL = folder
        try folderURL.setResourceValues(excluded)

        #if os(iOS)
        try sealed.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        // macOS has no per-file protection classes: the sealed bytes and the sandbox protect it.
        try sealed.write(to: url, options: [.atomic])
        #endif
        var written = url
        try written.setResourceValues(excluded)
    }

    /// Wipes the vault file and the two beside it. The Keychain key is left alone; without the files it
    /// protects nothing.
    func erase() throws {
        try? FileManager.default.removeItem(at: previousURL)
        try? FileManager.default.removeItem(at: setAsideURL)
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
    }
}
