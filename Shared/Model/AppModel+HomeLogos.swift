import CoreGraphics
import Foundation
import InglenookCore
import Observation

// Company logos by way of the family's own home (`HomeLogos`, 30 Dec 2026). The whole of the fixed list is sent and
// collected, whatever this family buys: nothing here is given a payment, a place or a bill. A logo for one other place is
// asked for only once the person has ticked it on the screen that says who sees what (`PlaceLogosView`).

/// The home's logos while Inglenook is open. In memory only, and empty once it locks.
@MainActor
@Observable
final class HomeLogoShelf {
    static let shared = HomeLogoShelf()

    fileprivate(set) var logos: [String: Data] = [:]
    fileprivate(set) var isAsking = false
    fileprivate(set) var problem: String?
    @ObservationIgnored fileprivate var isOpen = false
    /// It didn't work, so it isn't tried again by itself until the next unlock.
    @ObservationIgnored fileprivate var hasStopped = false
    @ObservationIgnored private var drawn: [String: CGImage] = [:]

    func image(for id: String) -> CGImage? {
        if let image = drawn[id] { return image }
        guard let bytes = logos[id], let image = PictureSizing.image(from: bytes, longestSide: CompanyLogos.side) else { return nil }
        drawn[id] = image
        return image
    }

    fileprivate func show(_ logos: [String: Data]) {
        self.logos = logos
        drawn = [:]
        isOpen = true
    }

    func clear() {
        logos = [:]
        drawn = [:]
        isAsking = false
        problem = nil
        isOpen = false
        hasStopped = false
    }
}

extension AppModel {
    var homeLogoShelf: HomeLogoShelf { .shared }

    /// Off until switched on. Off deletes them, with the key to their file.
    func setHomeLogos(_ on: Bool) {
        guard on != vault.homeAbilities.logos.isOn, !on || vault.isAnAdultsPhone else { return }
        if !on { eraseHomeLogos() }
        update { $0.homeAbilities.logos.setOn(on) }
        if on { Task { await collectHomeLogos(asked: true) } }
    }

    func eraseHomeLogos() {
        homeLogoShelf.clear()
        if !isUITest { HomeLogoStore().erase() }
    }

    /// Opens the file the first time a mark is on screen.
    func openHomeLogos() async {
        let shelf = homeLogoShelf, mark = openMark
        guard state == .unlocked, vault.homeLogosOn, !shelf.isOpen, !isUITest, let key = vault.homeAbilities.logos.fileKey else { return }
        shelf.isOpen = true
        let book = await Task.detached(priority: .userInitiated) { HomeLogoStore().load().flatMap { try? HomeLogoBook.open($0, key: key) } }.value
        guard stillOpen(mark), let book, shelf.logos.isEmpty else { return }
        shelf.show(book.logos)
    }

    /// Collects the whole list when it is due, or on a tap. It goes by the clock and what the home has ready, and by nothing
    /// of the family's. Every page is a line in the Sent log.
    func collectHomeLogos(asked: Bool = false) async {
        let shelf = homeLogoShelf, mark = openMark
        guard state == .unlocked, vault.homeLogosOn, !shelf.isAsking, asked || vault.homeAbilities.logos.isDue(now: Date()),
              let key = vault.homeAbilities.logos.fileKey else { return }
        if !asked, shelf.hasStopped { return }
        if !asked, let until = homeLinkActivity.quietUntil, Date() < until { return }
        shelf.isAsking = true
        shelf.problem = nil
        await openHomeLogos()
        guard stillOpen(mark) else { return }
        defer { if stillOpen(mark) { shelf.isAsking = false } }
        var run = HomeLogosRun(before: shelf.logos)
        do {
            while let errand = run.next {
                let plain = try await askHome(.logos, try HomeLogos.plain(errand), networkGuard: vault.homeAbilitiesGuard,
                                              purpose: "Company logos from your home, the whole list", sources: [.homeAbilities])
                guard stillOpen(mark), vault.homeLogosOn, vault.homeAbilities.logos.fileKey == key else { return }
                run.take(try HomeLinkAnswer.read(HomeLogos.Answer.self, from: plain))
            }
            let done = run
            if !isUITest {
                let saved = await Task.detached(priority: .utility) { (try? HomeLogoStore().save(HomeLogoBook(done.logos).sealed(key: key))) != nil }.value
                guard stillOpen(mark) else { return }
                // Switched off meanwhile: the file goes again.
                guard vault.homeLogosOn, vault.homeAbilities.logos.fileKey == key else { return HomeLogoStore().erase() }
                guard saved else { return shelf.problem = "Inglenook couldn't save the logos on this device. Try again." }
            }
            shelf.show(done.logos)
            update { $0.collected(done, at: Date()) }
        } catch {
            guard stillOpen(mark), !Task.isCancelled else { return }
            shelf.hasStopped = true
            shelf.problem = Self.abilityWords(error, during: .asking)
        }
    }

    /// The home may be asked for the logos of ticked places: both sources are on, and the money lock is open to keep them in.
    var findsLogosAtHome: Bool { vault.placeLogosAtHomeOn && offersPlaceLogos && moneyOpen != nil }
}

/// The logos of ticked places, by way of the home: each company sees the home's internet address, and not this phone's.
/// Given to `getPlaceLogos` in place of the phone (`PhoneSiteLogos`), so they are kept just as those are.
@MainActor
final class HomeSiteLogos: SiteLogoSource {
    private let model: AppModel
    /// The sites left ticked, and no others.
    private let ticked: [String]
    private var ends: [String: LogoFind.End] = [:]

    init(model: AppModel, allowed: Set<String>) {
        self.model = model
        ticked = allowed.sorted()
    }

    func logo(on site: String) async -> LogoFind {
        if let end = ends[site] { return LogoFind(domain: site, end: end, bytes: 0) }
        guard let start = ticked.firstIndex(of: site) else { return LogoFind(domain: site, end: .stopped, bytes: 0) }
        // A few go in one message, this one first.
        let some = Array(ticked[start...].filter { ends[$0] == nil }.prefix(HomeLogos.mostToFind))
        do {
            guard model.findsLogosAtHome else { return LogoFind(domain: site, end: .stopped, bytes: 0) }
            let plain = try await model.askHome(.logos, try HomeLogos.find(some),
                                                // Looked at again as it goes: a switch or the money lock may have closed while it waited.
                                                networkGuard: model.findsLogosAtHome ? model.vault.homeAbilitiesGuard : NetworkGuard(allowing: []),
                                                purpose: "Logos for places, by way of your home", sources: [.homeAbilities])
            let found = HomeLogos.found(try HomeLinkAnswer.read(HomeLogos.Answer.self, from: plain), for: some)
            for one in some {
                // Drawn again here, small, as one from a site is.
                ends[one] = found[one].flatMap { PlacePicture.logo(from: $0)?.jpeg }.map(LogoFind.End.logo) ?? .nothing
            }
            return LogoFind(domain: site, end: ends[site] ?? .nothing, bytes: 0)
        } catch is NetworkGuardError {
            return LogoFind(domain: site, end: .stopped, bytes: 0)
        } catch {
            return LogoFind(domain: site, end: .noAnswer, bytes: 0)
        }
    }
}
