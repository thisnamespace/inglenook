import Foundation

// The family's own server: Ollama or Home Assistant at an address they typed, at home or over their
// own Tailscale network (Michael, 26 Dec 2026). iOS allows plain http only to an address on the
// network the device is in, so what can work depends on how the address is written.

extension HostName {
    /// How an address is written, which decides what iOS allows and what to say when it can't be reached.
    public enum Place: Sendable, Equatable {
        /// "homeassistant.local", or an address such as 192.168.1.20.
        case home
        /// "server": a short name, which the home router or Tailscale's MagicDNS may know.
        case shortName
        /// "server.tail1234.ts.net": Tailscale's full name, over https only.
        case tailnetName
        /// 100.64.0.0 to 100.127.255.255, the addresses Tailscale gives out.
        case tailnetAddress
        /// Anything else, such as a name on the internet.
        case elsewhere
    }

    public static func place(of input: String) -> Place? {
        guard let host = host(of: input) else { return nil }
        if host == "ts.net" || host.hasSuffix(".ts.net") { return .tailnetName }
        if host == "localhost" || host.hasSuffix(".local") { return .home }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        if parts.count == 4, parts.allSatisfy({ $0.map { (0...255).contains($0) } ?? false }), let a = parts[0], let b = parts[1] {
            if a == 100, (64...127).contains(b) { return .tailnetAddress }
            if a == 10 || a == 127 || (a == 192 && b == 168) || (a == 172 && (16...31).contains(b)) || (a == 169 && b == 254) { return .home }
            return .elsewhere
        }
        if host.contains(":") {
            // An IPv6 address, which is typed whole. At home only when it can't be reached from outside:
            // this machine (::1), link-local (fe80::/10) or unique-local (fc00::/7).
            let bare = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            if bare == "::1" { return .home }
            guard let first = bare.split(separator: ":", omittingEmptySubsequences: false).first.flatMap({ UInt16($0, radix: 16) }) else { return .elsewhere }
            return first & 0xFFC0 == 0xFE80 || first & 0xFE00 == 0xFC00 ? .home : .elsewhere
        }
        return host.contains(".") ? .elsewhere : .shortName
    }

    /// Why an address can't work as it is typed, or nil when it may. Said before anything is sent.
    public static func problem(with input: String) -> String? {
        guard let place = place(of: input), scheme(of: input) == "http" else { return nil }
        switch place {
        case .home, .shortName, .tailnetAddress:
            return nil
        case .tailnetName:
            // Only when http was typed: without it, `scheme` gives https for these names.
            return "A .ts.net name needs https. Turn on HTTPS and Serve in Tailscale and type it without http://, or use the server's 100. address."
        case .elsewhere:
            return "That isn't an address on your own network, so it needs https:// in front."
        }
    }

    /// What to check when an address the family typed doesn't answer.
    public static func unreachable(_ input: String) -> String {
        switch place(of: input) {
        case .tailnetName, .tailnetAddress:
            "Check Tailscale is connected on this device and on your server, and that the server is on."
        case .shortName:
            "Check the server is on. A short name needs you to be at home, or Tailscale to be connected on this device."
        case .home:
            "Check it's on and that this device is on the same network. Away from home, use its Tailscale address."
        case .elsewhere, nil:
            "Check the address and the connection."
        }
    }
}

extension BrainSends {
    /// Where a brain's words go, for the row in Settings, Brain: this device, Apple, a named company
    /// or the family's own server.
    public static func destination(of brain: BrainSettings) -> String {
        switch brain.kind {
        case .onDevice: "Nowhere. They stay on this device"
        case .privateCloud: "Apple"
        case .claude: "Anthropic, in the cloud"
        case .openAI: "OpenAI, in the cloud"
        case .gemini: "Google, in the cloud"
        case .ollama: brain.hosts.first.map { "Your own server, \($0)" } ?? "Your own server, once it has an address"
        }
    }
}
