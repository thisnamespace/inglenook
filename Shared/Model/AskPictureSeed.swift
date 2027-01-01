#if DEBUG
import Foundation
import InglenookCore

/// "-InglenookSeedAskPicture person" (or page, both, code or plain), with "-InglenookSeedWebSearch" and
/// "-InglenookSeedEveryday": Pictures you ask about on, and a drawn plate beside the box that the checks say that of until it
/// is cropped. "child" after it makes the device a child's. Nothing goes, and no real photo is in this repository (rule 7).
@MainActor
enum AskPictureSeed {
    private nonisolated static let words: [String] = {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-InglenookUITestMode"), let flag = arguments.firstIndex(of: "-InglenookSeedAskPicture") else { return [] }
        return arguments[(flag + 1)...].prefix { !$0.hasPrefix("-") }.map { $0 }
    }()
    private static var isOpened = false

    /// Once, as the box comes up.
    static func open(in model: AppModel) async {
        guard model.isUITest, !words.isEmpty, !isOpened, let photo = FoodPhotoSeed.photo else { return }
        isOpened = true
        model.update { vault in
            vault.policy.set(Grant(access: .read), for: .askPictures)
            // As the first unlock does, which a test starts after.
            vault.profiles.ensureOwner()
            guard words.contains("child"), let index = vault.profiles.people.firstIndex(where: { $0.id == vault.profiles.owner }) else { return }
            vault.profiles.people[index].stage = .child
        }
        await model.addAskPicture(photo)
    }

    nonisolated static func findings(_ picture: CleanPicture, cropped: Bool) -> FoodPhotoFindings {
        func has(_ word: String) -> Bool { !cropped && words.contains(word) }
        let letter = Array(repeating: "Dear Juno, the meeting has moved to the hall", count: 20)
        return FoodPhotoFindings(picture: picture.id, faces: 0, people: has("person") || has("both") ? 1 : 0, document: 0,
                                 codes: has("code") ? ["An invented ticket"] : [], text: has("page") || has("both") ? letter : [])
    }
}
#endif
