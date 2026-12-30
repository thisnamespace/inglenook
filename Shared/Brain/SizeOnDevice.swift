import Foundation
import InglenookCore
#if canImport(FoundationModels)
import FoundationModels

/// One label and nothing else: guided generation holds Apple's on-device AI to the three.
@available(iOS 26.0, macOS 26.0, *)
@Generable(description: "How hard a question is to answer well")
struct GuidedSize {
    @Guide(description: "small, middle or large, as the instructions say", .anyOf(ModelSize.allCases.map(\.rawValue)))
    var size: String
}
#endif

/// Asks Apple's on-device AI how big a model a question needs (`SizeByDevice`, which says why it is off for now). Only
/// the question's own words are put to it, on this device, and nothing is kept.
enum OnDeviceSizer {
    /// Its label, or nil when it refused, gave no label or took longer than it has.
    @MainActor
    static func label(for words: String, limit: Duration = SizeByDevice.limit) async -> ModelSize? {
        await withCheckedContinuation { continuation in
            let first = FirstLabel(continuation)
            let asking = Task { @MainActor in
                let said = try? await ask(words)
                first.give(said)
            }
            Task { @MainActor in
                try? await Task.sleep(for: limit)
                asking.cancel()
                first.give(nil)
            }
        }
    }

    /// The same with no limit on it, for Check sizes.
    static func ask(_ words: String) async throws -> ModelSize? {
        #if DEBUG
        // A UI test's stand-in answers questions, and doesn't sort them.
        if UITestBrain.mode != nil { return nil }
        #endif
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            let session = OnDeviceModel.session(instructions: SizeByDevice.instructions)
            let options = GenerationOptions(temperature: 0)
            let label = try await session.respond(to: SizeByDevice.prompt(words), generating: GuidedSize.self, options: options).content
            return SizeByDevice.read(label.size)
        }
        #endif
        throw BrainError.unreadableResponse(OnDeviceBrain.unavailableReason)
    }
}

/// Answers once, with whichever comes first.
@MainActor
private final class FirstLabel {
    private var answer: CheckedContinuation<ModelSize?, Never>?

    init(_ answer: CheckedContinuation<ModelSize?, Never>) { self.answer = answer }

    func give(_ size: ModelSize?) {
        answer?.resume(returning: size)
        answer = nil
    }
}
