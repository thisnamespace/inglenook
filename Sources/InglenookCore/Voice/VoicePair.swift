import Foundation

/// The two voices a look suggests, a woman's and a man's, by starter name (Michael, 26 Dec 2026,
/// 19:35 UTC). The user picks one; neither is chosen for them.
///
/// | Look | Woman | Man |
/// | --- | --- | --- |
/// | Standard | the voice chosen now, Emma to start | George |
/// | Warm, with both private voices in the build | Family voice 1 | Family voice 2 |
/// | Warm, in every other build | Crisp and cheerful | Calm and deep |
/// | Future | Clear and bright | Steady and low |
public struct VoicePair: Equatable, Sendable {
    public var woman: String
    public var man: String

    public init(woman: String, man: String) {
        self.woman = woman
        self.man = man
    }

    /// The pair a look suggests.
    /// - Parameters:
    ///   - chosen: the name of the voice that speaks now, if one is chosen. Only Standard uses it.
    ///   - found: the private voices whose files are in this build (`MadeVoice.Kind`). Empty in a release build.
    public static func suggested(for look: Look, chosen: String? = nil, found: Set<MadeVoice.Kind> = []) -> VoicePair {
        switch look {
        case .standard:
            let now = chosen.map { ProfileText.oneLine($0) } ?? ""
            return VoicePair(woman: now.isEmpty ? MadeVoice.Starter.emma : now, man: MadeVoice.Starter.george)
        case .warm:
            guard found.contains(.family), found.contains(.familyMale) else {
                return VoicePair(woman: MadeVoice.Starter.crispAndCheerful, man: MadeVoice.Starter.calmAndDeep)
            }
            return VoicePair(woman: MadeVoice.Starter.familyVoice1, man: MadeVoice.Starter.familyVoice2)
        case .future:
            return VoicePair(woman: MadeVoice.Starter.clearAndBright, man: MadeVoice.Starter.steadyAndLow)
        }
    }

    /// The two as voices to speak with or save: a voice already made with the name first, then a
    /// starter or a private voice in this build. A name with neither (a made voice since deleted)
    /// is Crisp and cheerful.
    public func voices(made: [MadeVoice] = [], found: Set<MadeVoice.Kind> = []) -> (woman: MadeVoice, man: MadeVoice) {
        (MadeVoice.named(woman, made: made, found: found), MadeVoice.named(man, made: made, found: found))
    }
}

extension MadeVoice {
    /// The voice with this name: one made here first, then a starter or a private voice in this build,
    /// and Crisp and cheerful when there is none.
    public static func named(_ name: String, made: [MadeVoice] = [], found: Set<Kind> = []) -> MadeVoice {
        made.first { $0.name == name } ?? offered(found: found).first { $0.name == name } ?? crispAndCheerful
    }
}
