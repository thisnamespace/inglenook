#if canImport(FoundationModels)
import FoundationModels

/// Every session with Apple's on-device model starts here, with the model named. Apple's framework also has
/// a model on its servers (Private Cloud Compute), so none is left to a default that a later iOS could
/// change (Michael, 27 Dec 2026). `RepositoryRulesTests` checks that no other file opens a session, apart
/// from `PrivateCloudBrain`, which runs only when the user chose that brain.
@available(iOS 26.0, macOS 26.0, *)
enum OnDeviceModel {
    static func session(instructions: String) -> LanguageModelSession {
        LanguageModelSession(model: SystemLanguageModel.default, instructions: instructions)
    }
}
#endif
