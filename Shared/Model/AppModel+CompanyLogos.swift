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
    /// Each picture drawn once, by its address, or for one looked up by its bytes.
    @ObservationIgnored private var drawn: [String: CGImage] = [:]
    @ObservationIgnored private var drawnBytes: [Data: CGImage] = [:]

    var isRunning: Bool { done != nil }

    func image(for domain: String) -> CGImage? {
        guard let bytes = book?.logos[domain] else { return nil }
        if let image = drawn[domain] { return image }
        let image = PictureSizing.image(from: bytes, longestSide: 128)
        drawn[domain] = image
        return image
    }

    func image(from bytes: Data) -> CGImage? {
        if let image = drawnBytes[bytes] { return image }
        let image = PictureSizing.image(from: bytes, longestSide: 128)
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
    }
}

/// Company logos (Michael, 30 Dec 2026). A run asks for the whole of the fixed list, whatever this family has bought:
/// nothing here is given a payment, a place or a bill (`CompanyLogosTests` checks it).
extension AppModel {
    var companyLogoShelf: CompanyLogoShelf { .shared }
    var companyLogosHaveKey: Bool { vault.companyLogos?.apiKey != nil }

    // MARK: The switch and the key

    /// Keeps the key typed, after a check that it is the right kind of one, and starts the first run.
    func setLogoKey(_ typed: String) throws {
        let key = try CompanyLogos.key(typed: typed)
        guard state == .unlocked, vault.companyLogosOn else { return }
        update { vault in
            var kept = vault.companyLogos ?? CompanyLogosState()
            kept.apiKey = key
            vault.companyLogos = kept
        }
        askForCompanyLogos()
    }

    /// To type another, such as when Logo.dev refused this one. The logos that came stay.
    func removeLogoKey() { update { $0.companyLogos?.apiKey = nil } }

    /// As it is switched off: the file, its key and the Logo.dev key. A logo looked up for one place goes too, now if
    /// money is open and as it next opens if it isn't. Nothing shows one meanwhile.
    func forgetCompanyLogos() {
        eraseCompanyLogos()
        if vault.companyLogos != nil { update { $0.forgetCompanyLogos() } }
        if moneyOpen != nil { try? changeOpenMoney { $0.forgetLogos() } }
    }

    func eraseCompanyLogos() {
        companyLogoShelf.clear()
        if !isUITest { CompanyLogoStore().erase() }
    }

    // MARK: Showing them

    /// Opens the file the first time a mark is on screen.
    func openCompanyLogos() async {
        let shelf = companyLogoShelf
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
        guard state == .unlocked, vault.companyLogosOn, companyLogosHaveKey, !shelf.isRunning, !isUITest else { return }
        shelf.done = 0
        shelf.problem = nil
        shelf.run = Task { await runCompanyLogos(again: again) }
    }

    private func runCompanyLogos(again: Bool) async {
        let shelf = companyLogoShelf, mark = openMark
        await openCompanyLogos()
        guard stillOpen(mark), vault.companyLogosOn, let key = vault.companyLogos?.apiKey else { return }
        var book = shelf.book ?? LogoBook()
        if again { book.askAgain() }
        let list = CompanyLogos.toAsk(book)
        shelf.asking = list.count
        guard !list.isEmpty else { return shelf.done = nil }
        // The key to the file is saved before the file is.
        let fileKey = vault.companyLogos?.fileKey ?? SealedPicture.newKey()
        update { $0.companyLogos?.fileKey = fileKey }
        // One line for the run, before anything goes.
        let line = beginSend(EgressRecord(host: CompanyLogos.host, purpose: CompanyLogos.purpose(asking: list.count), sources: [.companyLogos], bytesSent: 0))
        var sent = 0, failures = 0, outcome = SendOutcome.answered, problem: String?
        for domain in list {
            guard !Task.isCancelled, stillOpen(mark), vault.companyLogosOn else { break }
            do {
                sent += domain.utf8.count
                if let request = CompanyLogos.request(domain: domain, key: key) {
                    switch try await companyLogo(request) {
                    case .logo(let picture): book.keep(picture, for: domain)
                    case .nothing: book.keep(nil, for: domain)
                    case .notYet: break
                    }
                }
                failures = 0
            } catch BrainError.provider(404, _) {
                book.keep(nil, for: domain)
                failures = 0
            } catch BrainError.provider(let status, _) {
                if let why = CompanyLogos.stops(status: status) {
                    problem = why
                    outcome = .refused
                    break
                }
                failures += 1
            } catch {
                failures += 1
            }
            if failures >= CompanyLogos.givesUpAfter {
                problem = "Logo.dev isn't answering. Check the connection, then carry on: what came is kept."
                outcome = .failed
                break
            }
            guard !Task.isCancelled, stillOpen(mark) else { break }
            shelf.done = (shelf.done ?? 0) + 1
            if (shelf.done ?? 0) % CompanyLogos.batch == 0 { await keepCompanyLogos(book, key: fileKey, mark: mark) }
        }
        finishSend(line, outcome, bytesSent: sent)
        await keepCompanyLogos(book, key: fileKey, mark: mark)
        guard !Task.isCancelled, stillOpen(mark) else { return }
        shelf.done = nil
        shelf.run = nil
        shelf.problem = problem
    }

    /// Writes the file, then what the vault says of it.
    private func keepCompanyLogos(_ book: LogoBook, key: Data, mark: LockWatch.Mark) async {
        guard stillOpen(mark), vault.companyLogosOn, vault.companyLogos != nil else { return }
        let saved = await Task.detached(priority: .utility) { (try? CompanyLogoStore().save(book.sealed(key: key))) != nil }.value
        // Locked meanwhile: the file is there with its key in the vault, and the next run counts it. Switched off
        // meanwhile: it goes again.
        guard stillOpen(mark) else { return }
        guard vault.companyLogosOn, vault.companyLogos != nil else { return CompanyLogoStore().erase() }
        guard saved else { return companyLogoShelf.problem = "Inglenook couldn't save the logos on this device. Try again." }
        companyLogoShelf.show(book)
        update { vault in
            vault.companyLogos?.count = book.logos.count
            vault.companyLogos?.left = CompanyLogos.toAsk(book).count
            vault.companyLogos?.lastAsked = Date()
        }
    }

    private enum OneLogo {
        case logo(Data)
        case nothing, notYet
    }

    /// Where it is, then the picture itself. Both through the guard, which allows Logo.dev and nobody else.
    private func companyLogo(_ request: URLRequest) async throws -> OneLogo {
        let networkGuard = vault.companyLogosGuard
        switch CompanyLogos.read(try await GuardedHTTP.send(request, networkGuard: networkGuard).data) {
        case .nothing: return .nothing
        case .notYet: return .notYet
        case .picture(let url):
            let data = try await GuardedHTTP.send(CompanyLogos.request(picture: url), networkGuard: networkGuard).data
            return CompanyLogos.isPicture(data) ? .logo(data) : .nothing
        }
    }

    // MARK: One place

    enum LogoLookUp {
        case found(Data)
        case problem(String)
    }

    /// Asks for one logo by the name on the screen, after the person's own tap. Nothing is kept until they say it's right.
    func lookUpLogo(named name: String) async -> LogoLookUp {
        guard state == .unlocked else { return .problem("Unlock Inglenook first.") }
        guard vault.companyLogosOn else { return .problem("Company logos is off, so nothing was sent.") }
        guard PlaceSorter.mayBeSent(name, shield: vault.appShield(now: Date())) else { return .problem("That name may say something private, so it wasn't sent.") }
        #if DEBUG
        // No network in UI tests: a drawing, never a company's.
        if isUITest { return CompanyLogosSeed.drawing.map(LogoLookUp.found) ?? .problem("There is no drawing.") }
        #endif
        guard let key = vault.companyLogos?.apiKey, let request = CompanyLogos.request(name: name, key: key) else {
            return .problem(CompanyLogos.KeyProblem.missing.message)
        }
        let mark = openMark
        do {
            let answer = try await logged(EgressRecord(host: CompanyLogos.host, purpose: CompanyLogos.onePurpose, sources: [.companyLogos], bytesSent: name.utf8.count)) {
                try await companyLogo(request)
            }
            guard stillOpen(mark) else { return .problem("Locked before the answer came back.") }
            switch answer {
            case .logo(let picture): return .found(picture)
            case .nothing: return .problem("Logo.dev has no logo for that name.")
            case .notYet: return .problem("Logo.dev is still finding that one. Try again in a few minutes.")
            }
        } catch BrainError.provider(404, _) {
            return .problem("Logo.dev has no logo for that name.")
        } catch BrainError.provider(let status, _) {
            return .problem(CompanyLogos.stops(status: status) ?? "Logo.dev answered with an error (\(status)).")
        } catch {
            return .problem("The answer didn't come. Check the connection and try again.")
        }
    }
}

// MARK: A picture chosen for one place

extension AppModel {
    /// What the person chose for places, while money is open. Nothing while it is locked.
    var placeLooks: PlaceLooks? { moneyOpen?.store.looks }

    /// Nil puts the place back as it was.
    func setPlaceLook(_ look: PlaceLook?, for place: String) throws { try changeOpenMoney { $0.setLook(look, for: place) } }

    func clearPlaceLooks() throws { try changeOpenMoney { $0.looks = nil } }
}
