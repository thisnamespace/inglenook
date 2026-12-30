import Foundation

/// The sealed file of company logos from the home, beside the vault, with the same protection and in no backup. What seals
/// it is `HomeLogoBook`, with a key in the vault, so nothing here opens while Inglenook is locked.
struct HomeLogoStore {
    private var fileURL: URL { VaultStore().fileURL.deletingLastPathComponent().appendingPathComponent("home-logos.sealed") }

    /// Nil when there is no file.
    func load() -> Data? { try? Data(contentsOf: fileURL) }

    /// The folder is there already: the vault made it.
    func save(_ sealed: Data) throws {
        #if os(iOS)
        try sealed.write(to: fileURL, options: [.atomic, .completeFileProtection])
        #else
        try sealed.write(to: fileURL, options: [.atomic])
        #endif
        var url = fileURL, excluded = URLResourceValues()
        excluded.isExcludedFromBackup = true
        try url.setResourceValues(excluded)
    }

    func erase() { try? FileManager.default.removeItem(at: fileURL) }
}
