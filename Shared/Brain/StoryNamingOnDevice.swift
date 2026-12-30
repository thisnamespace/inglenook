import Foundation
import InglenookCore
#if canImport(FoundationModels)
import FoundationModels
#endif

// A name for one chapter of a story, from Apple's model on this device, on a tap: nothing leaves the device. What it may
// be shown, and which of its names may be used, is decided by plain code (`StoryNaming`), and it only ever fills in a box.

#if canImport(FoundationModels)
@available(iOS 26.0, macOS 26.0, *)
@Generable(description: "A name for one chapter of a family's story")
struct GuidedChapterName {
    @Guide(description: "Two to five words, every one of them from the notes")
    var name: String
}
#endif

enum StoryNamingOnDevice {
    static var isAvailable: Bool { ShieldOnDevice.isAvailable }

    static func name(for notes: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            // A new session each time, so nothing from one chapter is in the next.
            let session = OnDeviceModel.session(instructions: StoryNaming.instructions)
            let response = try await session.respond(to: notes, generating: GuidedChapterName.self, options: GenerationOptions(sampling: .greedy))
            return response.content.name
        }
        #endif
        throw BrainError.unreadableResponse(OnDeviceStatus.deviceNotEligible.message)
    }
}
