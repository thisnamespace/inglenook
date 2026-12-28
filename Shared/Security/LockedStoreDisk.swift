import Foundation
import InglenookCore

/// Where a locked store's sealed file is kept: beside the vault, with the same protection, in no
/// backup. What seals it is `LockedStoreFile`; this only reads and writes the bytes.
struct LockedStoreDisk {
    let store: LockedStoreID

    private var fileURL: URL {
        VaultStore().fileURL.deletingLastPathComponent().appendingPathComponent("\(store.rawValue).sealed")
    }

    /// Nil when there is no file.
    func load() throws -> Data? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        return try Data(contentsOf: fileURL)
    }

    /// The folder is there already: the vault made it.
    func save(_ sealed: Data) throws {
        #if os(iOS)
        try sealed.write(to: fileURL, options: [.atomic, .completeFileProtection])
        #else
        try sealed.write(to: fileURL, options: [.atomic])
        #endif
        var url = fileURL
        var excluded = URLResourceValues()
        excluded.isExcludedFromBackup = true
        try url.setResourceValues(excluded)
    }

    func erase() throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        try FileManager.default.removeItem(at: fileURL)
    }
}
