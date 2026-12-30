import CoreGraphics
import Foundation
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

extension AppModel {
    /// Where a picture is kept, or nil while that is switched off.
    private func livePictures(in place: StoryPicture.Place) -> (any LivePictureSource)? {
        switch place {
        case .photos:
            guard vault.policy.allows(.read, on: .photos), photos.allowed else { return nil }
            return photos
        case .home:
            // The family's shared photos join here once this build has a home that offers them.
            return nil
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
