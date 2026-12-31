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
        #expect(line == "The AI runs on this device and sends nothing.")
        #expect(BrainSends.reach(of: .onDevice, hasKey: false) == .staysOnDevice)
    }

    /// Settings, Privacy says both in one line, and only what is so of each brain.
    @Test func privacySaysItOnce() {
        func line(_ brains: [BrainSettings], noServers: Bool, keys: Set<BrainKind> = []) -> String {
            BrainSends.privacyLine(for: brains, noServers: noServers) { keys.contains($0) }
        }
        #expect(line([.onDevice], noServers: true) == "The AI runs on this device, and Inglenook may not contact any server right now.")
        // With something else on, such as Gmail, only the AI's half is so.
        #expect(line([.onDevice], noServers: false) == Self.line([.onDevice]))
        let noKey = line([BrainSettings(kind: .claude)], noServers: true)
        #expect(noKey.hasPrefix("The AI sends nothing.") && noKey.hasSuffix("Inglenook may not contact any server right now."))
        // Apple's framework sends for Private Cloud Compute, so the line never says nothing goes.
        let apple = line([BrainSettings(kind: .privateCloud)], noServers: true)
        #expect(apple == Self.line([BrainSettings(kind: .privateCloud)]))
    }

    @Test func aCloudBrainWithAKeyNamesWhereItGoes() {
        let line = Self.line([BrainSettings(kind: .claude)], keys: [.claude])
        #expect(line.contains("Claude (Anthropic)"))
        #expect(line.contains("It goes to Anthropic's servers."))
        #expect(line.contains("Sent log"))
        #expect(!line.contains("sends nothing"))
        #expect(!line.contains("runs on this device"))
    }

    @Test func aCloudBrainWithoutAKeySendsNothing() {
        let line = Self.line([BrainSettings(kind: .claude)])
        #expect(line == "The AI sends nothing. Claude (Anthropic) has no key yet, so nothing is sent to it.")
        // Not on the device either: the line doesn't claim where a brain with no key runs.
        #expect(!line.contains("runs on this device"))
        #expect(!line.contains("api.anthropic.com"))
    }

    /// The reach names the host, for a row. The line, which is a footer, says the company instead:
    /// a footer may hyphenate a host into a different address (Michael's answer 97, 27 Dec 2026).
    @Test(arguments: [BrainKind.claude, .openAI, .gemini])
    func eachBrainOnYourKeyNamesItsOwnPlace(kind: BrainKind) {
        let brain = BrainSettings(kind: kind)
        #expect(BrainSends.reach(of: brain, hasKey: false) == .noKey)
        #expect(BrainSends.reach(of: brain, hasKey: true) == .sends(to: brain.hosts[0]))
        let line = Self.line([brain], keys: [kind])
        #expect(line.contains("It goes to \(BrainSends.inWords(kind))."))
        #expect(!line.contains(brain.hosts[0]))
    }

    /// No footer line names a host, for any brain.
    @Test func noLineNamesAHost() {
        let brains = BrainKind.allCases.map { BrainSettings(kind: $0, ollamaHost: "192.168.1.20:11434") }
        let line = Self.line(brains, keys: Set(BrainKind.allCases))
        for host in brains.flatMap(\.hosts) { #expect(!line.contains(host), "\(host) in \(line)") }
        #expect(!line.contains(":11434") && !line.contains("192.168"))
    }

    @Test func privateCloudComputeNamesAppleAndNeedsNoKey() {
        let line = Self.line([BrainSettings(kind: .privateCloud)])
        #expect(line.contains("goes to Apple Private Cloud Compute."))
        #expect(line.contains("Sent log"))
    }

    @Test func ollamaNamesItsAddressOnceThereIsOne() {
        let none = Self.line([BrainSettings(kind: .ollama)])
        #expect(none == "The AI sends nothing. Ollama on your network has no address yet, so nothing is sent to it.")
        let typed = Self.line([BrainSettings(kind: .ollama, ollamaHost: "192.168.1.20:11434")])
        #expect(typed.contains("goes to your Ollama computer on your network."))
        #expect(!typed.contains("192.168.1.20"))
    }

    /// Standard on the device and one feature on a cloud brain: the line still names the send.
    @Test func aFeaturesCloudBrainIsNamedBesideTheOnDeviceOne() {
        let line = Self.line([.onDevice, BrainSettings(kind: .openAI)], keys: [.openAI])
        #expect(line.contains("ChatGPT (OpenAI)"))
        #expect(line.contains("OpenAI's servers"))
        #expect(!line.contains("sends nothing"))
    }

    /// One brain with a key and one without: the first is named, and the second is said to get nothing.
    @Test func aBrainWithAKeyAndOneWithoutAreBothSaid() {
        let line = Self.line([BrainSettings(kind: .claude), BrainSettings(kind: .gemini)], keys: [.claude])
        #expect(line.contains("goes to Anthropic's servers."))
        #expect(line.hasSuffix("Gemini (Google) has no key yet, so nothing is sent to it."))
        #expect(!line.contains("generativelanguage.googleapis.com"))
    }

    /// The same provider with two models is one place, said once.
    @Test func oneProviderWithTwoModelsIsSaidOnce() {
        let line = Self.line([BrainSettings(kind: .claude), BrainSettings(kind: .claude, model: "another-model")], keys: [.claude])
        #expect(line.components(separatedBy: "Anthropic's servers").count == 2)
    }
}
