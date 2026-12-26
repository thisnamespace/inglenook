import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import InglenookCore

/// Addresses for the family's own server. Every one is invented.
@Suite("The family's own server")
struct OwnServerTests {
    @Test func eachWayOfWritingAnAddressIsKnown() {
        let expected: [(String, HostName.Place?)] = [
            ("192.168.1.20:11434", .home), ("10.0.0.4", .home), ("172.20.1.1", .home), ("homeassistant.local:8123", .home),
            ("server:11434", .shortName), ("100.101.102.103:11434", .tailnetAddress), ("100.20.1.1", .elsewhere),
            ("server.tail1234.ts.net", .tailnetName), ("https://Server.Tail1234.ts.net/", .tailnetName),
            ("example.com", .elsewhere), ("nots.net", .elsewhere), ("", nil)
        ]
        for (address, place) in expected { #expect(HostName.place(of: address) == place, "\(address)") }
    }

    @Test func aTailscaleNameGoesOverHttps() throws {
        #expect(HostName.scheme(of: "server.tail1234.ts.net") == "https")
        #expect(HostName.scheme(of: "http://server.tail1234.ts.net") == "http")
        #expect(HostName.scheme(of: "100.101.102.103:11434") == "http")
        let brain = BrainSettings(kind: .ollama, model: "sample", ollamaHost: "server.tail1234.ts.net")
        let request = try BrainRequest.make(settings: brain, apiKey: nil, system: "s", user: "u")
        #expect(request.url?.absoluteString == "https://server.tail1234.ts.net/api/chat")
        // And only that host is allowed.
        #expect(brain.hosts == ["server.tail1234.ts.net"])
    }

    @Test func whatCannotWorkIsSaidBeforeSending() throws {
        #expect(HostName.problem(with: "192.168.1.20:11434") == nil)
        #expect(HostName.problem(with: "server.tail1234.ts.net") == nil)
        #expect(HostName.problem(with: "https://example.com") == nil)
        #expect(try #require(HostName.problem(with: "http://server.tail1234.ts.net")).contains("https"))
        #expect(try #require(HostName.problem(with: "example.com")).contains("https://"))
    }

    @Test func aServerThatDoesNotAnswerSaysWhatToCheck() {
        let away = BrainSettings(kind: .ollama, model: "sample", ollamaHost: "100.101.102.103:11434")
        #expect(BrainRouting.reason(URLError(.timedOut), brain: away).contains("Tailscale is connected"))
        #expect(BrainKeyCheck.problem(URLError(.cannotFindHost), kind: .ollama, address: "server.tail1234.ts.net").contains("Tailscale is connected"))
        #expect(HostName.unreachable("192.168.1.20").contains("same network"))
    }

    @Test func settingsSaysWhereTheWordsGo() {
        #expect(BrainSends.destination(of: .onDevice).contains("this device"))
        #expect(BrainSends.destination(of: BrainSettings(kind: .claude)).contains("Anthropic"))
        #expect(BrainSends.destination(of: BrainSettings(kind: .ollama, ollamaHost: "server:11434")) == "Your own server, server")
        #expect(BrainSends.destination(of: BrainSettings(kind: .ollama)).contains("once it has an address"))
    }
}
