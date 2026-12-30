import Foundation
import InglenookCore

/// Gets the logo from one site the person has allowed. This phone does it. Something else of the family's may one day do
/// it in its place, so nothing else here knows how it is done.
@MainActor
protocol SiteLogoSource {
    func logo(on site: String) async -> LogoFind
}

/// From this phone: the site sees its internet address. One line in the Sent log for each.
struct PhoneSiteLogos: SiteLogoSource {
    let model: AppModel
    /// The sites left ticked, and no others.
    let allowed: Set<String>

    func logo(on site: String) async -> LogoFind {
        #if DEBUG
        // No network in UI tests: a drawing in place of the logo.
        if model.isUITest { return LogoFind(domain: site, end: PlaceLogosSeed.logo, bytes: 0) }
        #endif
        let line = model.beginSend(EgressRecord(host: site, purpose: PlaceLogos.fetchPurpose, sources: [.placeLogos], bytesSent: 0))
        let find = await model.findLogo(on: site, usingMobileData: true) { model.vault.placeLogoGuard(for: $0, of: site, allowed: allowed) }
        let outcome: SendOutcome? = switch find.end {
        case .logo, .nothing: .answered
        case .noAnswer, .offline: .failed
        // Switched off before anything went, so there is nothing to list.
        case .stopped: find.bytes == 0 ? nil : .failed
        }
        model.finishSend(line, outcome, bytesSent: find.bytes)
        return find
    }
}

/// Logos for places that aren't on the fixed list (`PlaceLogos`): their websites from Claude, then a logo from each site
/// allowed. Both only on a tap. It is given names and nothing else, so no amount, day or account can go with them.
extension AppModel {
    /// Never on a child's own device.
    var offersPlaceLogos: Bool { vault.costAsker != .child }

    /// What came back, by name.
    struct Websites {
        var found: [String: String] = [:]
        /// Asked about, and Claude wasn't sure.
        var unsure: [String] = []
        /// Why it stopped, with whatever came before it.
        var problem: String?
    }

    /// Sends the names on the screen to Claude, after the person's own tap.
    func askForWebsites(_ names: [String]) async -> Websites {
        guard state == .unlocked, offersPlaceLogos, moneyOpen != nil else { return Websites(problem: "Open the money lock first.") }
        // Checked again here, whatever the screen passed.
        let shield = vault.appShield(now: Date())
        let names = Array(names.filter { PlaceSorter.mayBeSent($0, shield: shield) }.prefix(PlaceLogos.most))
        var websites = Websites()
        #if DEBUG
        // No network in UI tests: invented sites, and none for the last.
        if isUITest {
            websites.found = PlaceLogosSeed.sites(names)
            websites.unsure = names.filter { websites.found[$0] == nil }
            return lookedFor(websites)
        }
        #endif
        let mark = openMark
        do {
            guard !names.isEmpty else { throw PlaceLogos.Refusal.nothing }
            try await agreeCost(BrainSettings(kind: .claude, model: placeLogosModel), CostEstimate.websites(places: names.count))
            for start in stride(from: 0, to: names.count, by: PlaceLogos.together) {
                let some = Array(names[start..<min(start + PlaceLogos.together, names.count)])
                let reply = try await searchForWebsites(some)
                guard stillOpen(mark) else { throw LockedMeanwhile() }
                // Its web search was down, so these haven't been looked for.
                guard reply.searches > 0 else {
                    websites.problem = "Claude couldn't search the web just now. Try again later."
                    break
                }
                let sites = PlaceLogos.sites(in: reply, names: some)
                websites.found.merge(sites) { $1 }
                websites.unsure += some.filter { sites[$0] == nil }
            }
        } catch let stopped as CostNotAgreed {
            websites.problem = stopped.localizedDescription
        } catch let locked as LockedMeanwhile {
            return Websites(problem: locked.localizedDescription)
        } catch let refusal as PlaceLogos.Refusal {
            websites.problem = refusal.message
        } catch let stopped as FamilyKeyStopped {
            websites.problem = stopped.localizedDescription
        } catch BrainError.provider(let status, _) {
            websites.problem = status == 401 || status == 403 ? "Claude refused the key. Check it in Settings, Brain." : "Claude answered with an error (\(status))."
        } catch is NetworkGuardError {
            websites.problem = PlaceLogos.Refusal.off.message
        } catch {
            websites.problem = "The answer didn't come. Check the connection and try again."
        }
        guard stillOpen(mark) else { return Websites(problem: LockedMeanwhile().localizedDescription) }
        return lookedFor(websites)
    }

    private var placeLogosModel: String? { vault.brain.kind == .claude ? vault.brain.model : nil }

    /// One answer for a few names, carried on where Claude paused.
    private func searchForWebsites(_ names: [String]) async throws -> WebSearch.Reply {
        let mark = openMark
        var whole: WebSearch.Reply?, paused: [[String: Any]]?
        for _ in 0...PriceCheck.maxContinuations {
            let left = min(vault.placeLogoSearches(on: Date()), PlaceLogos.together - (whole?.searches ?? 0))
            // What came before it ran out still counts.
            if left <= 0, let whole { return whole }
            // Built afresh each time from the switch and the key as they are now.
            let request = try PlaceLogos.request(names, on: vault.placeLogosOn, apiKey: vault.brainKey(for: .claude), model: placeLogosModel,
                                                 searches: left, paused: paused)
            let networkGuard = vault.placeLogosGuard
            // Without the names, as for Sort places: the vault opens without the money lock.
            let sent = try await logged(EgressRecord(host: PlaceLogos.host, purpose: PlaceLogos.purpose, sources: [.placeLogos],
                                                     bytesSent: request.httpBody?.count ?? 0)) {
                try await counted(request, networkGuard: networkGuard, for: .placeLogos)
            }
            guard stillOpen(mark) else { throw LockedMeanwhile() }
            let read = try WebSearch.reply(from: sent.data, kind: .claude)
            countSearches(read.searches)
            paused = read.paused
            let sofar = whole.map { $0.carriedOn(by: read) } ?? read
            if paused == nil { return sofar }
            whole = sofar
        }
        guard let whole else { throw BrainError.unreadableResponse("no reply") }
        return whole
    }

    /// Remembers the ones with no answer, so they aren't offered again unless the person ticks them.
    private func lookedFor(_ websites: Websites) -> Websites {
        guard !websites.unsure.isEmpty else { return websites }
        var websites = websites
        do { try leavePlaceLogos(websites.unsure) } catch { websites.problem = websites.problem ?? error.localizedDescription }
        return websites
    }

    /// Looked for, and left with their tile.
    func leavePlaceLogos(_ names: [String]) throws { try changeOpenMoney { $0.lookedForLogos(of: names) } }

    /// Gets the logo from each site left ticked, by name, one site at a time, and keeps each as that place's picture.
    /// Gives how many came, and why it stopped if it did.
    func getPlaceLogos(_ sites: [String: String], from source: (any SiteLogoSource)? = nil,
                       progress: (Int) -> Void) async -> (got: Int, problem: String?) {
        guard state == .unlocked, offersPlaceLogos, moneyOpen != nil else { return (0, "Open the money lock first.") }
        let source: any SiteLogoSource = source ?? PhoneSiteLogos(model: self, allowed: Set(sites.values)), mark = openMark
        // Two places may have one site, which is asked once.
        var finds: [String: LogoFind.End] = [:], got = 0, none: [String] = [], silent: [String] = [], problem: String?
        for (name, site) in sites.sorted(by: { $0.key < $1.key }) {
            let end: LogoFind.End
            if let before = finds[site] { end = before } else { end = await source.logo(on: site).end }
            finds[site] = end
            guard stillOpen(mark) else { return (got, LockedMeanwhile().localizedDescription) }
            switch end {
            case .logo(let picture):
                do {
                    try setPlaceLook(PlaceLook(siteLogo: picture), for: name)
                    got += 1
                } catch {
                    problem = error.localizedDescription
                }
            case .nothing: none.append(name)
            case .noAnswer: silent.append(name)
            case .offline: problem = "The connection went. What came is kept."
            case .stopped: problem = "It was switched off before it finished. What came is kept."
            }
            if problem != nil { break }
            progress(got + none.count + silent.count)
        }
        // A site with no answer has none to give only if others answered. Otherwise it is the connection.
        if got == 0, none.isEmpty, !silent.isEmpty {
            problem = problem ?? "None of the sites answered. Check the connection and try again."
        } else {
            none += silent
        }
        if !none.isEmpty {
            do { try leavePlaceLogos(none) } catch { problem = problem ?? error.localizedDescription }
        }
        return (got, problem)
    }
}

#if DEBUG
/// "-InglenookSeedPlaceLogos" beside "-InglenookSeedSpent": Logos for other places on, with invented websites and a drawing
/// for each logo. No name or site is real, and nothing is asked (rule 7).
enum PlaceLogosSeed {
    static let isOn = SpentSeed.isOn && ProcessInfo.processInfo.arguments.contains("-InglenookSeedPlaceLogos")

    /// None for the last of several, as when Claude isn't sure.
    static func sites(_ names: [String]) -> [String: String] {
        let sure = names.count > 1 ? names.dropLast() : names[...]
        return Dictionary(sure.map { ($0, $0.replacingOccurrences(of: " ", with: "-") + ".example") }) { $1 }
    }

    static var logo: LogoFind.End { CompanyLogosSeed.drawing.map(LogoFind.End.logo) ?? .nothing }
}
#endif
