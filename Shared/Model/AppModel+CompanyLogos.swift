import CoreGraphics
import Foundation
import InglenookCore
import Observation

/// The logos while Inglenook is open, and how a run is going. In memory only, and empty once it locks.
@MainActor
@Observable
final class CompanyLogoShelf {
    static let shared = CompanyLogoShelf()

    fileprivate(set) var book: LogoBook?
    /// How far a run has got.
    fileprivate(set) var done: Int?
    fileprivate(set) var asking = 0
    /// Why the last run stopped.
    fileprivate(set) var problem: String?
    @ObservationIgnored fileprivate var opening = false
    @ObservationIgnored fileprivate var run: Task<Void, Never>?
    /// Whether a file from an earlier source, which nothing can open, has been cleared away.
    @ObservationIgnored fileprivate var isSwept = false
    /// Each picture drawn once, by its address, or for the person's own photo by its bytes.
    @ObservationIgnored private var drawn: [String: CGImage] = [:]
    @ObservationIgnored private var drawnBytes: [Data: CGImage] = [:]

    var isRunning: Bool { done != nil }

    func image(for domain: String) -> CGImage? {
        guard let bytes = book?.logos[domain] else { return nil }
        if let image = drawn[domain] { return image }
        let image = PictureSizing.image(from: bytes, longestSide: CompanyLogos.side)
        drawn[domain] = image
        return image
    }

    func image(from bytes: Data) -> CGImage? {
        if let image = drawnBytes[bytes] { return image }
        let image = PictureSizing.image(from: bytes, longestSide: CompanyLogos.side)
        drawnBytes[bytes] = image
        return image
    }

    fileprivate func show(_ book: LogoBook) {
        self.book = book
        drawn = [:]
    }

    func clear() {
        run?.cancel()
        run = nil
        done = nil
        asking = 0
        problem = nil
        opening = false
        book = nil
        drawn = [:]
        drawnBytes = [:]
        BundledLogoShelf.shared.clear()
    }
}

/// Company logos (Michael, 30 Dec 2026). A run asks for the whole of the fixed list, each company at its own site,
/// whatever this family has bought: nothing here is given a payment, a place or a bill (`CompanyLogosTests` checks it).
extension AppModel {
    var companyLogoShelf: CompanyLogoShelf { .shared }

    /// A build that came with the logos has no need of the switch, so there is one way and not two. Where it was switched
    /// on before, it is still in Connections, to switch off.
    var offersLogoDownload: Bool { !BundledLogoShelf.shared.isInBuild }

    // MARK: The switch

    /// As it is switched off: the file and its key.
    func forgetCompanyLogos() {
        eraseCompanyLogos()
        if vault.companyLogos != nil { update { $0.forgetCompanyLogos() } }
    }

    func setLogosUseMobileData(_ on: Bool) { update { $0.companyLogos?.usesMobileData = on } }

    func eraseCompanyLogos() {
        companyLogoShelf.clear()
        if !isUITest { CompanyLogoStore().erase() }
    }

    // MARK: Showing them

    /// Opens the file the first time a mark is on screen.
    func openCompanyLogos() async {
        let shelf = companyLogoShelf
        if state == .unlocked, vault.companyLogos == nil, !shelf.isSwept, !isUITest {
            shelf.isSwept = true
            CompanyLogoStore().erase()
        }
        guard state == .unlocked, vault.companyLogosOn, shelf.book == nil, !shelf.opening, !isUITest, let key = vault.companyLogos?.fileKey else { return }
        shelf.opening = true
        let mark = openMark
        let book = await Task.detached(priority: .userInitiated) { CompanyLogoStore().load().flatMap { try? LogoBook.open($0, key: key) } }.value
        guard stillOpen(mark) else { return }
        // Empty where the file has gone, so it isn't looked for again until the next unlock.
        if shelf.book == nil { shelf.show(book ?? LogoBook()) }
        shelf.opening = false
    }

    // MARK: Getting them

    /// Asks for the whole list, or carries on where the last run stopped. `again` starts it over.
    func askForCompanyLogos(again: Bool = false) {
        let shelf = companyLogoShelf
        guard state == .unlocked, vault.companyLogosOn, offersLogoDownload, !shelf.isRunning, !isUITest else { return }
        // Kept from the first run on, so the vault knows which source was said yes to.
        if vault.companyLogos == nil { update { $0.companyLogos = CompanyLogosState() } }
        shelf.done = 0
        shelf.problem = nil
        shelf.run = Task { await runCompanyLogos(again: again) }
    }

    private func runCompanyLogos(again: Bool) async {
        let shelf = companyLogoShelf, mark = openMark
        await openCompanyLogos()
        guard stillOpen(mark), !Task.isCancelled, vault.companyLogosOn, let settings = vault.companyLogos else { return }
        var run = LogoRun(shelf.book ?? LogoBook(), again: again)
        let list = run.list, mobile = settings.usesMobileData
        shelf.asking = list.count
        guard !list.isEmpty else { return shelf.done = nil }
        // The key to the file is saved before the file is.
        let fileKey = settings.fileKey ?? SealedPicture.newKey()
        update { $0.companyLogos?.fileKey = fileKey }
        // One line for the run, before anything goes.
        let line = beginSend(EgressRecord(host: CompanyLogos.sentTo(asking: list.count), purpose: CompanyLogos.purpose(asking: list.count),
                                          sources: [.companyLogos], bytesSent: 0))
        // A few sites at a time, each begun in the list's own order.
        await withTaskGroup(of: LogoFind.self) { group in
            var next = 0
            while next < min(CompanyLogos.atOnce, list.count) {
                let domain = list[next]
                next += 1
                group.addTask { await self.findCompanyLogo(domain, usingMobileData: mobile) }
            }
            while let find = await group.next() {
                run.take(find)
                guard !Task.isCancelled, stillOpen(mark), vault.companyLogosOn, run.stop == nil else {
                    group.cancelAll()
                    break
                }
                shelf.done = run.done
                if run.done > 0, run.done % CompanyLogos.batch == 0 { await keepCompanyLogos(run.book, key: fileKey, mark: mark) }
                if next < list.count {
                    let domain = list[next]
                    next += 1
                    group.addTask { await self.findCompanyLogo(domain, usingMobileData: mobile) }
                }
            }
        }
        let finished = !Task.isCancelled && stillOpen(mark) && vault.companyLogosOn
        if finished { run.finish() }
        finishSend(line, run.stop == nil ? .answered : .failed, bytesSent: run.bytes)
        // Switched off meanwhile, and maybe on again: this run's logos aren't the new one's.
        guard finished, !Task.isCancelled else { return }
        await keepCompanyLogos(run.book, key: fileKey, mark: mark)
        guard !Task.isCancelled, stillOpen(mark) else { return }
        shelf.done = nil
        shelf.run = nil
        // One that couldn't be saved has said so already.
        shelf.problem = run.stop?.words(usingMobileData: mobile) ?? shelf.problem
    }

    /// Writes the file, then what the vault says of it.
    private func keepCompanyLogos(_ book: LogoBook, key: Data, mark: LockWatch.Mark) async {
        guard stillOpen(mark), vault.companyLogosOn, vault.companyLogos?.fileKey == key else { return }
        let saved = await Task.detached(priority: .utility) { (try? CompanyLogoStore().save(book.sealed(key: key))) != nil }.value
        // Locked meanwhile: the file is there with its key in the vault, and the next run counts it. Switched off
        // meanwhile: it goes again.
        guard stillOpen(mark) else { return }
        guard vault.companyLogosOn, vault.companyLogos?.fileKey == key else { return CompanyLogoStore().erase() }
        guard saved else { return companyLogoShelf.problem = "Inglenook couldn't save the logos on this device. Try again." }
        companyLogoShelf.show(book)
        update { vault in
            vault.companyLogos?.count = book.logos.count
            vault.companyLogos?.left = CompanyLogos.toAsk(book).count
            vault.companyLogos?.lastAsked = Date()
        }
    }

    // MARK: One company

    private func findCompanyLogo(_ domain: String, usingMobileData mobile: Bool) async -> LogoFind {
        await findLogo(on: domain, usingMobileData: mobile) { vault.companyLogosGuard(for: $0, of: domain) }
    }

    /// Looks for one company's logo on its own site, a request at a time (`LogoHunt`). For Company logos, and for a site
    /// the person allowed (`PlaceLogos`).
    /// - Parameter guarded: the guard for one address, made afresh for each request, so switching off stops the next.
    func findLogo(on domain: String, usingMobileData mobile: Bool, guarded: (URL) -> NetworkGuard) async -> LogoFind {
        var best: Data?, bytes = 0
        func end(_ otherwise: LogoFind.End) -> LogoFind { LogoFind(domain: domain, end: best.map(LogoFind.End.logo) ?? otherwise, bytes: bytes) }
        guard var hunt = LogoHunt(domain: domain) else { return end(.nothing) }
        while let step = hunt.next() {
            // Where the answer was in the end, after any redirect on the same site.
            var at = step.url
            do {
                var answer: GuardedHTTP.Fetched?
                for _ in 0...ShopAddress.mostRedirects {
                    // No sooner than a person would, and not at all once stopped.
                    if bytes > 0 { try await Task.sleep(for: .seconds(CompanyLogos.pause)) }
                    try Task.checkCancellation()
                    var request = step.request(at: at)
                    request.allowsCellularAccess = mobile
                    request.allowsExpensiveNetworkAccess = mobile
                    let networkGuard = guarded(at)
                    try networkGuard.check(at)
                    bytes += at.absoluteString.utf8.count
                    let got = try await GuardedHTTP.fetch(request, networkGuard: networkGuard, atMost: step.mostBytes)
                    guard let place = got.movedTo else {
                        answer = got
                        break
                    }
                    guard let next = ShopAddress.next(place, from: at) else { throw CompanyLogos.LedAway() }
                    at = next
                }
                guard let last = answer else { throw CompanyLogos.LedAway() }
                switch step.want {
                case .picture:
                    guard !last.wasCut else { continue }
                    let data = last.data
                    let drawn = await Task.detached(priority: .utility) { PlacePicture.logo(from: data) }.value
                    if let drawn, hunt.took(side: drawn.side) { best = drawn.jpeg }
                case .page:
                    if last.kind?.lowercased().contains("html") == true { hunt.read(page: last.data, at: at) }
                case .manifest:
                    if !last.wasCut { hunt.read(manifest: last.data, at: at) }
                }
            } catch {
                // iOS says so in its own way when only mobile data is left and this may not use it.
                if (error as? URLError)?.networkUnavailableReason != nil { return end(.offline) }
                switch CompanyLogos.trouble(error) {
                case .offline: return end(.offline)
                case .leftAlone: return end(.nothing)
                case .notThere: continue
                case .noAnswer: if !hunt.triesWithoutWWW() { return end(.noAnswer) }
                case .timedOut: return end(.noAnswer)
                case .stopped: return end(.stopped)
                }
            }
        }
        return end(.nothing)
    }
}

// MARK: A picture chosen for one place

extension AppModel {
    /// What the person chose for places, while money is open. Nothing while it is locked.
    var placeLooks: PlaceLooks? { moneyOpen?.store.looks }

    /// Nil puts the place back as it was.
    func setPlaceLook(_ look: PlaceLook?, for place: String) throws { try changeOpenMoney { $0.setLook(look, for: place) } }

    func clearPlaceLooks() throws { try changeOpenMoney { $0.looks = nil } }

    /// The person's own photos of places. Off deletes them.
    func setUsesPlacePhotos(_ on: Bool) throws { try changeOpenMoney { $0.setUsesPhotos(on) } }

    /// Their photo for one place, cut square and drawn again small (Michael's decision, 30 Dec 2026). The one they chose
    /// is held in memory while that is done, and no longer.
    func setPlacePhoto(_ photo: Data, for place: String) async throws {
        let mark = openMark
        guard let small = await Task.detached(priority: .userInitiated, operation: { PlacePicture.photo(from: photo) }).value else {
            throw PictureProblem.unreadable
        }
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        try setPlaceLook(PlaceLook(photo: small), for: place)
    }
}
