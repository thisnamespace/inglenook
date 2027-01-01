import Foundation
import Testing
@testable import InglenookCore

/// The list in Settings of every server Inglenook may contact. Everything here is invented (rule 7).
@Suite("The servers Settings lists")
struct AllowedServersTests {
    @Test func aFreshInstallHasNone() {
        #expect(Vault.fresh.allowedServers.isEmpty && Vault.fresh.allowedServers(shown: true).isEmpty)
    }

    /// Every source that names a server. The three left out are off until something else is there too.
    static let withServers: [ConnectorID] = {
        let needMore: Set<ConnectorID> = [.webSearch, .foodPhotos, .fridgePhotos]
        return ConnectorManifest.all.filter { !$0.hosts.isEmpty && !needMore.contains($0.id) }.map { $0.id }
    }()

    private static func withKeys() -> Vault {
        var vault = Vault.fresh
        for kind in [BrainKind.claude, .openAI, .gemini] { vault.setBrainKey("sk-invented", for: kind) }
        vault.ways.setRailKey("invented")
        return vault
    }

    /// A source that can't work without a key is off until it has one, wherever that is said.
    @Test(arguments: [ConnectorID.newStickers, .fridgePhotos, .askPictures, .placeSorting, .placeLogos, .storyPictures, .nationalRail])
    func oneWithoutItsKeyIsOffAndReachesNobody(id: ConnectorID) {
        var vault = Vault.fresh
        #expect(vault.lacksKey(for: id) && !vault.isOn(id))
        vault.policy.set(Grant(access: .read), for: id)
        #expect(!vault.isOn(id) && vault.allowedServers.isEmpty && vault.networkGuard.allowedHosts.isEmpty)
        #expect(vault.workingPolicy.grant(for: id).access == .off)
        // The switch is as it was left, so the key brings it back.
        #expect(vault.policy.grant(for: id).access == .read)
        var keyed = Self.withKeys()
        #expect(!keyed.isOn(id))
        keyed.policy.set(Grant(access: .read), for: id)
        #expect(keyed.isOn(id) && keyed.workingPolicy == keyed.policy)
    }

    /// Naming foods needs no key, so Food photos is on without one, and only its send waits for one.
    @Test func aSourceThatWorksWithoutAKeyIsOnWithoutOne() throws {
        #expect(try FoodPhotoTests.adults(key: nil).isOn(.foodPhotos))
        var vault = Vault.fresh
        vault.policy.set(Grant(access: .read), for: .calendar)
        #expect(vault.isOn(.calendar) && !vault.isOn(.reminders))
    }

    @Test(arguments: AllowedServersTests.withServers)
    func everySourceWithAServerIsListedByItself(id: ConnectorID) {
        var vault = Self.withKeys()
        vault.policy.set(Grant(access: .read), for: id)
        let servers = vault.allowedServers
        #expect(!servers.isEmpty, "\(id) can reach a server that Settings doesn't list")
        if id == .companyLogos {
            #expect(servers.hosts.isEmpty && servers.sites.count == 1, "Its own screen names a couple of hundred sites")
        } else {
            let missing = Set(ConnectorManifest.manifest(for: id).hosts).subtracting(servers.hosts)
            #expect(missing.isEmpty, "\(id)")
        }
    }

    @Test func theHeadlinesAreListedOnlyWhileTheyAreOn() {
        var vault = Vault.fresh
        vault.policy.set(Grant(access: .read), for: .news)
        #expect(vault.allowedServers == AllowedServers(hosts: [BBCNews.host], sites: []))
        vault.policy.set(.off, for: .news)
        #expect(vault.allowedServers.isEmpty)
    }

    @Test func aSearchAndAPhotoListTheirOneCompany() throws {
        var vault = Vault.fresh
        vault.agreeToWebSearch(.openAI, perQuestion: 2, perDay: 10, at: ShieldFamily.now)
        #expect(vault.allowedServers.isEmpty && !vault.isOn(.webSearch))
        vault.setBrainKey("sk-invented", for: .openAI)
        #expect(vault.allowedServers.hosts == ["api.openai.com"] && vault.isOn(.webSearch))
        #expect(try FoodPhotoTests.adults().allowedServers.hosts == [FoodPhotoAsk.host])
        #expect(try FoodPhotoTests.adults(key: nil).allowedServers.isEmpty)
    }

    /// A site somebody allowed can say where they spend, so it is never named here.
    @Test func sitesThatWereAllowedAreSaidInWords() {
        var vault = Self.withKeys()
        vault.policy.set(Grant(access: .read), for: .placeLogos)
        vault.record(EgressRecord(host: "quayside.example", purpose: PlaceLogos.fetchPurpose, sources: [.placeLogos], bytesSent: 0))
        let servers = vault.allowedServers
        #expect(servers.hosts == [PlaceLogos.host] && servers.sites.count == 1)
        #expect(!servers.sites.joined().contains("quayside"))
    }

    /// Whichever of its switches is on, the home is on the list once.
    @Test func theHomeIsListedForEachOfItsSwitches() throws {
        var vault = Vault.fresh
        vault.profiles = ProfileBook(people: [HomeAbilityTests.sam], owner: HomeAbilityTests.sam.id)
        vault.setHomeLink(try HomeAbilityTests.linked().phone)
        let home = vault.homeLinkGuard(shown: true).allowedHosts.sorted()
        #expect(!home.isEmpty && vault.allowedServers(shown: true).hosts == home && vault.allowedServers(shown: false).isEmpty)
        vault.policy.set(.off, for: .homeLink)
        #expect(vault.allowedServers(shown: true).isEmpty)
        vault.setHomeAbilities(.read)
        #expect(vault.allowedServers(shown: true).hosts == home)
        vault.setHomeAbilities(.off)
        vault.policy.set(Grant(access: .readWrite), for: .homeControl)
        #expect(vault.allowedServers(shown: true).hosts == home)
    }
}
