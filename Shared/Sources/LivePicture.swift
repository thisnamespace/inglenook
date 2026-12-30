import CoreGraphics
import Foundation
import ImageIO
import InglenookCore

// A picture by reference: drawn from where it is kept each time it comes on screen, held in memory while it is looked
// at, and never copied into Inglenook. One that has gone, is hidden, or is only in iCloud is nil, and whatever it went
// with carries on without it.

/// Somewhere pictures are kept, read live.
@MainActor
protocol LivePictureSource {
    /// - Parameter side: the longest side it will be shown at, in pixels.
    func livePicture(_ id: String, side: CGFloat) async -> CGImage?
}

/// This person's own Photos library, as Photos has it now.
extension PhotoLibrarySource: LivePictureSource {
    func livePicture(_ id: String, side: CGFloat) async -> CGImage? { await image(id, side: side) }
}

/// The family's shared photos, asked of the linked home each time one is looked at.
private struct HomePictures: LivePictureSource {
    let shared: any SharedPhotoSource

    init(_ shared: any SharedPhotoSource) { self.shared = shared }

    func livePicture(_ id: String, side: CGFloat) async -> CGImage? {
        guard let data = try? await shared.picture(of: id, large: side > 600),
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: max(side, 1)]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

extension AppModel {
    /// Where a picture is kept, or nil while that is switched off.
    private func livePictures(in place: StoryPicture.Place) -> (any LivePictureSource)? {
        switch place {
        case .photos:
            guard vault.policy.allows(.read, on: .photos), photos.allowed else { return nil }
            return photos
        case .home:
            // Nil while the home isn't linked, or photos from it are off.
            return sharedPhotos.map(HomePictures.init)
        }
    }

    /// A story's picture, as it is now. Nil once Inglenook has locked, whatever was being read.
    func livePicture(_ picture: StoryPicture, side: CGFloat) async -> CGImage? {
        guard mayKeepStories else { return nil }
        #if DEBUG
        if isUITest, picture.id.hasPrefix(StorySeed.drawn) { return StorySeed.picture(picture.id) }
        #endif
        let mark = openMark
        let image = await livePictures(in: picture.place)?.livePicture(picture.id, side: side)
        return stillOpen(mark) ? image : nil
    }
}
