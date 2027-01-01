import Foundation

/// Every server Inglenook may contact right now, for the list in Settings. Most sources share `Vault.networkGuard`. The
/// ones with a guard of their own are added here, so a source with a new guard has to be added too. One
/// without the key it needs reaches none (`Vault.lacksKey`).
public struct AllowedServers: Sendable, Equatable {
    /// By name, in order.
    public var hosts: [String]
    /// Sites that depend on what is asked for, each in words: there may be hundreds, and one may say where somebody spends.
    public var sites: [String]

    public var isEmpty: Bool { hosts.isEmpty && sites.isEmpty }
}

extension Vault {
    public var allowedServers: AllowedServers { allowedServers(shown: HomeLink.isShown) }

    func allowedServers(shown: Bool) -> AllowedServers {
        let searching = isOn(.webSearch) ? webSearchGuard(searchingWith: webSearch.kind) : NetworkGuard(allowing: [])
        let guards = [networkGuard, searching, foodPhotoGuard, fridgePhotoGuard, askPicturesGuard, newsGuard, placeLogosGuard, storyPicturesGuard,
                      homeLinkGuard(shown: shown), homeControlGuard(shown: shown), homeAbilitiesGuard(shown: shown)]
        let hosts = guards.reduce(into: Set<String>()) { $0.formUnion($1.allowedHosts) }
        var sites: [String] = []
        if companyLogosOn { sites.append("Each company\u{2019}s own site, for Company logos") }
        if isOn(.placeLogos) { sites.append("The sites you allow, for Logos for other places") }
        if productPicturesOn { sites.append("The shops you allow, for Product pictures") }
        if policy.allows(.read, on: .gmail) { sites.append("A sender\u{2019}s own site, when you tap to unsubscribe") }
        return AllowedServers(hosts: hosts.sorted(), sites: sites)
    }
}
