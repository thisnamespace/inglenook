import CoreGraphics
import Foundation
import InglenookCore

/// Story friends (`StoryFriends`): characters a child made up, on a grown-up's device. Nothing here is sent anywhere:
/// a story is what an AI is told of them for (`AppModel+StoryBooks`), and a picture what one paints them for (`AppModel+StoryPaint`). Each drawing is sealed beside the vault, as a collection's pictures are.
extension AppModel {
    var mayKeepStoryFriends: Bool { mayKeepStories }

    /// Changes them and nothing else. Returns why not, in words for the screen, or nil.
    @discardableResult
    func changeStoryFriends(_ change: (inout StoryFriends) throws -> Void) -> String? {
        guard mayKeepStoryFriends else { return "Story friends are for a grown-up's device." }
        var friends = vault.storyFriends
        do { try change(&friends) } catch { return error.localizedDescription }
        if friends != vault.storyFriends { update { $0.storyFriends = friends } }
        return nil
    }

    /// Seals a drawing in its file, drawn again small and without where or when a photo was taken, and returns its
    /// identifier for a friend to point at. The file is first, so a friend never points at one that wasn't saved. One
    /// that no friend is given goes as any unused picture does (`dropUnusedPictures`). It is quick and on the spot, so
    /// that a drawing can be sealed as Inglenook locks.
    func sealStoryDrawing(_ image: CGImage) throws -> ItemPicture.ID {
        guard state == .unlocked, let jpeg = PictureSizing.jpeg(of: image, longestSide: SealedPicture.longestSide) else {
            throw PictureProblem.unreadable
        }
        let key = vault.pictureKey ?? SealedPicture.newKey(), id = UUID()
        let sealed = try SealedPicture.seal(jpeg, id: id, key: key)
        if isUITest { testPictures[id] = sealed } else { try CollectionPictureStore().save(sealed, id: id) }
        if vault.pictureKey == nil { update { $0.pictureKey = key } }
        return id
    }

    /// A friend's drawing, decoded no larger than it will be shown.
    func storyDrawing(_ id: ItemPicture.ID, longestSide: Int) async -> CGImage? {
        guard mayKeepStoryFriends else { return nil }
        return await picture(ItemPicture(id: id, from: .yourPhoto, added: Date()), longestSide: longestSide)
    }

    /// Deletes a friend, and their drawing with them. The file goes only once the vault without them is on the disk.
    func deleteStoryFriend(_ id: StoryFriend.ID) {
        guard let friend = vault.storyFriends.friend(id), changeStoryFriends({ $0.delete(id) }) == nil else { return }
        dropStoryDrawings(friend.pictureIDs)
    }

    /// Deletes a story, and its painted pictures with it.
    func deleteStory(_ id: HomeStory.ID) {
        guard let story = vault.storyFriends.story(id), changeStoryFriends({ $0.deleteStory(id) }) == nil else { return }
        dropStoryDrawings(story.pictureIDs)
    }

    func deleteAllStoryFriends() {
        let drawings = Array(vault.storyFriends.pictureIDs)
        guard changeStoryFriends({ $0.deleteEverything() }) == nil else { return }
        dropStoryDrawings(drawings)
    }

    /// Deletes the files of drawings that nothing points at any more.
    func dropStoryDrawings(_ drawings: [ItemPicture.ID?]) {
        saveNow()
        guard saveProblem == nil, !isUITest else { return }
        for drawing in drawings.compactMap({ $0 }) where !vault.keptPictureIDs.contains(drawing) {
            CollectionPictureStore().delete(drawing)
        }
    }
}
