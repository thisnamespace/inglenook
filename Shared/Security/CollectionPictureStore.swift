import CoreGraphics
import Foundation
import ImageIO
import InglenookCore
import UniformTypeIdentifiers

/// The sealed picture files, one for each, in a folder beside the vault. In no backup, like the vault.
/// The key is in the vault, so nothing here opens while Inglenook is locked.
struct CollectionPictureStore {
    private var folder: URL {
        VaultStore().fileURL.deletingLastPathComponent().appendingPathComponent("pictures", isDirectory: true)
    }

    private func file(_ id: ItemPicture.ID) -> URL { folder.appendingPathComponent("\(id.uuidString).sealed") }

    func save(_ sealed: Data, id: ItemPicture.ID) throws {
        #if os(iOS)
        let attributes: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.complete]
        #else
        let attributes: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        #endif
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: attributes)
        var excluded = URLResourceValues()
        excluded.isExcludedFromBackup = true
        var folderURL = folder, fileURL = file(id)
        try folderURL.setResourceValues(excluded)
        #if os(iOS)
        try sealed.write(to: fileURL, options: [.atomic, .completeFileProtection])
        #else
        try sealed.write(to: fileURL, options: [.atomic])
        #endif
        try fileURL.setResourceValues(excluded)
    }

    func load(_ id: ItemPicture.ID) -> Data? { try? Data(contentsOf: file(id)) }

    /// The picture each file here is of.
    func all() -> Set<ItemPicture.ID> {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return Set(files.filter { $0.pathExtension == "sealed" }.compactMap { UUID(uuidString: $0.deletingPathExtension().lastPathComponent) })
    }

    func delete(_ id: ItemPicture.ID) { try? FileManager.default.removeItem(at: file(id)) }

    func eraseAll() { try? FileManager.default.removeItem(at: folder) }
}

/// Making a picture smaller, the right way up and free of what a photo carries besides the picture: where
/// and when it was taken, and on what. Drawing it again leaves all of that behind.
enum PictureSizing {
    static func jpeg(from data: Data, longestSide: Int) -> Data? {
        image(from: data, longestSide: longestSide).flatMap { jpeg(of: $0, longestSide: longestSide) }
    }

    /// The same for a picture already decoded, such as one cut from a page.
    static func jpeg(of image: CGImage, longestSide: Int) -> Data? {
        let made = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(made, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8,
                                                         kCGImageDestinationImageMaxPixelSize: longestSide] as [CFString: Any] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? made as Data : nil
    }

    static func image(from data: Data, longestSide: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longestSide,
            kCGImageSourceShouldCacheImmediately: true
        ] as [CFString: Any] as CFDictionary)
    }
}
