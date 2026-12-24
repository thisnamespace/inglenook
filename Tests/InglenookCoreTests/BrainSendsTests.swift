import Foundation
import Testing
@testable import InglenookCore

/// Settings says what the brain sends in one line. The words must match the brain in use: the
/// promise is that nothing leaves except through a channel the user switched on (rule 1).
@Suite("What the brain sends")
struct BrainSendsTests {
    static func line(_ brains: [BrainSettings], keys: Set<BrainKind> = []) -> String {
        BrainSends.line(for: brains) { keys.contains($0) }
    }

    @Test func theOnDeviceBrainSendsNothing() {
        let line = Self.line([.onDevice])
        #expect(line == "The brain runs on this device and sends nothing.")
        #expect(BrainSends.reach(of: .onDevice, hasKey: false) == .staysOnDevice)
    }

    @Test func aCloudBrainWithAKeyNamesWhereItGoes() {
        let line = Self.line([BrainSettings(kind: .claude)], keys: [.claude])
        #expect(line.contains("Claude (Anthropic)"))
        #expect(line.contains("api.anthropic.com"))
        #expect(line.contains("Sent log"))
        #expect(!line.contains("sends nothing"))
        #expect(!line.contains("runs on this device"))
    }

    @Test func aCloudBrainWithoutAKeySendsNothing() {
        let line = Self.line([BrainSettings(kind: .claude)])
        #expect(line == "The brain sends nothing. Claude (Anthropic) has no key yet, so nothing is sent to it.")
        // Not on the device either: the line doesn't claim where a brain with no key runs.
        #expect(!line.contains("runs on this device"))
        #expect(!line.contains("api.anthropic.com"))
    }

    @Test(arguments: [BrainKind.claude, .openAI, .gemini])
    func eachBrainOnYourKeyNamesItsOwnHost(kind: BrainKind) {
        let brain = BrainSettings(kind: kind)
        #expect(BrainSends.reach(of: brain, hasKey: false) == .noKey)
        #expect(BrainSends.reach(of: brain, hasKey: true) == .sends(to: brain.hosts[0]))
        #expect(Self.line([brain], keys: [kind]).contains(brain.hosts[0]))
    }

    @Test func privateCloudComputeNamesAppleAndNeedsNoKey() {
        let line = Self.line([BrainSettings(kind: .privateCloud)])
        #expect(line.contains("goes to Apple Private Cloud Compute."))
        #expect(line.contains("Sent log"))
    }

    @Test func ollamaNamesItsAddressOnceThereIsOne() {
        let none = Self.line([BrainSettings(kind: .ollama)])
        #expect(none == "The brain sends nothing. Ollama on your network has no address yet, so nothing is sent to it.")
        let typed = Self.line([BrainSettings(kind: .ollama, ollamaHost: "192.168.1.20:11434")])
        #expect(typed.contains("goes to 192.168.1.20 on your network."))
    }

    /// Standard on the device and one feature on a cloud brain: the line still names the send.
    @Test func aFeaturesCloudBrainIsNamedBesideTheOnDeviceOne() {
        let line = Self.line([.onDevice, BrainSettings(kind: .openAI)], keys: [.openAI])
        #expect(line.contains("ChatGPT (OpenAI)"))
        #expect(line.contains("api.openai.com"))
        #expect(!line.contains("sends nothing"))
    }

    /// One brain with a key and one without: the first is named, and the second is said to get nothing.
    @Test func aBrainWithAKeyAndOneWithoutAreBothSaid() {
        let line = Self.line([BrainSettings(kind: .claude), BrainSettings(kind: .gemini)], keys: [.claude])
        #expect(line.contains("goes to api.anthropic.com."))
        #expect(line.hasSuffix("Gemini (Google) has no key yet, so nothing is sent to it."))
        #expect(!line.contains("generativelanguage.googleapis.com"))
    }

    /// The same provider with two models is one place, said once.
    @Test func oneProviderWithTwoModelsIsSaidOnce() {
        let line = Self.line([BrainSettings(kind: .claude), BrainSettings(kind: .claude, model: "another-model")], keys: [.claude])
        #expect(line.components(separatedBy: "api.anthropic.com").count == 2)
    }
}
