import CoreGraphics
import Foundation
import ImageIO
import InglenookCore

// Fix and Find pictures, one job (Michael, 30 Dec 2026): work out the range and look it up on the web, put the
// names right, add the rest with their makers' numbers, find a picture of each, and show it all once to look
// through. Nothing in the collection changes before that one tap. Each send goes the way the parts it is made of
// always do: web search with its shield, caps and guard, and a page or a picture only from a site agreed to by
// name, through `GuardedHTTP` and a guard for that one host. It is all in the Sent log (rules 1, 2 and 4).
// Here are the job, its searches, its requests and the one tap. `AppModel+CollectionFinds.swift` has the looking,
// and `AppModel+CollectionChoices.swift` what the person can do in the review, and what a lock keeps.

/// The job under way, kept while its sheet is closed. It goes on when the person leaves, and what it found waits on Home
/// (`AppModel+AwayCollection.swift`, `KeptCollectionJob`).
@MainActor @Observable
final class CollectionJob {
    enum Kind: Equatable {
        /// Names, the rest of the range, numbers and pictures.
        case fix
        /// Pictures only, for everything with none or for these.
        case pictures(only: Set<CollectionItem.ID>?)
        /// What shops ask now, for everything still to find or for these.
        case prices(only: Set<CollectionItem.ID>?)

        var name: String {
            switch self {
            case .fix: "fix"
            case .pictures: "findPictures"
            case .prices: "checkPrices"
            }
        }
    }

    enum Stage: Equatable {
        case idle
        /// Something has to be switched on first.
        case setUp
        case working(CollectionStep)
        /// Which of these sites may be asked.
        case sites([PictureSites.Offer])
        case review
        case adding
        case added(String)
        /// Nothing came of it, and why.
        case stopped(String)
    }

    var stage = Stage.idle
    var kind = Kind.fix
    var collectionID: ItemCollection.ID?
    var review: CollectionReview?
    /// The pictures found, small and drawn again on this device, by the thing each is of.
    var pictures: [CollectionItem.ID: AppModel.NewPicture] = [:]
    /// The pictures of the things in the range there are to choose from.
    var choicePictures: [RangeEntry.ID: AppModel.NewPicture] = [:]
    /// The range's own list, as far as it has been read.
    var range = RangeList(range: "")
    /// What didn't go as hoped, said plainly in the review.
    var notes: [String] = []
    /// Why the web couldn't be searched, when that is something to switch on.
    var webSearchNeed: String?
    /// The thing another picture is being looked for.
    var trying: CollectionItem.ID?
    /// Stop was tapped, and it is putting together what it has.
    var isStopping = false
    /// Its row on Home, while it is looking and until it is dealt with.
    var away: AwayResult?
    /// Its sheet is open in front of the person, so Home needn't say it is done.
    var isWatched = false
    @ObservationIgnored var name = ""
    /// What it has of the vault while Inglenook is locked, and only then (`Vault.handedToCollectionJob`), and which of its
    /// things may be looked up, by id.
    @ObservationIgnored var given: Vault?
    @ObservationIgnored var clearNames: CollectionSearch.ClearNames?
    /// It came to something that needs Inglenook open, such as asking the AI what it remembers.
    @ObservationIgnored var isPaused = false
    /// The person is being asked about what it may cost.
    @ObservationIgnored var isAgreeing = false
    /// The collection before and after Add, for the one Undo.
    var before: ItemCollection?
    var after: ItemCollection?

    /// The pages found for each thing, best first.
    @ObservationIgnored var pages: [CollectionItem.ID: [URL]] = [:]
    /// More pictures to try for each thing, best first.
    @ObservationIgnored var leads: [CollectionItem.ID: [PictureLead]] = [:]
    @ObservationIgnored var work: Task<Void, Never>?
    @ObservationIgnored var answer: CheckedContinuation<SiteAnswer, Never>?
    /// Pages with many of the range on them, to read for all of them at once.
    @ObservationIgnored var lists: [URL] = []
    /// The site that lists the range.
    @ObservationIgnored var rangeSite: String?
    /// Pages read in this run, each once.
    @ObservationIgnored var read: Set<URL> = []
    /// Things a search has been run for, those whose names stay here, and why a search didn't run.
    @ObservationIgnored var searched: Set<CollectionItem.ID> = []
    @ObservationIgnored var held: Set<CollectionItem.ID> = []
    @ObservationIgnored var searchProblem: String?
    /// Only these are being looked for again.
    @ObservationIgnored var again: Set<CollectionItem.ID>?
    /// Which run is the latest, so a stopped one that ends late changes nothing.
    @ObservationIgnored var run = 0
    /// This run's line in the Sent log for each host.
    @ObservationIgnored var lines: [String: UUID] = [:]
    /// When each host was last asked, so none is asked faster than a person would.
    @ObservationIgnored var asked: [String: Date] = [:]
    /// When the last barcodes were looked up. Kept from run to run: the limit is by the minute.
    @ObservationIgnored var lookedUp: [Date] = []
    /// Hosts that said no in this run.
    @ObservationIgnored var refused: Set<String> = []

    /// True until it is done with: it is working, or waits to be looked through.
    var isBusy: Bool {
        switch stage {
        case .working, .sites, .review, .adding: true
        case .idle, .setUp, .added, .stopped: false
        }
    }

    var isWorking: Bool { if case .working = stage { true } else { false } }

    /// A web search may be on its way.
    var isSearching: Bool {
        switch stage {
        case .working(.range), .working(.pages): true
        default: false
        }
    }

    /// A few words for a row or a reply: "Pictures, 9 of 18", "Found 14 of 18. Look through them."
    var status: CollectionJobStatus {
        switch stage {
        case .idle: CollectionJobStatus(words: "", needsYou: false)
        case .setUp: CollectionJobStatus(words: "Something has to be switched on first.", needsYou: true)
        case .working(let step): CollectionJobStatus(words: isStopping ? "Stopping" : step.words, needsYou: false)
        case .sites(let offers): CollectionJobStatus(words: "Found pages at \(offers.count == 1 ? offers[0].site : "\(offers.count) sites"). Choose which Inglenook may ask.", needsYou: true)
        case .review: CollectionJobStatus(words: review?.statusWords ?? "", needsYou: true)
        case .adding: CollectionJobStatus(words: "Adding", needsYou: false)
        case .added(let words): CollectionJobStatus(words: words, needsYou: false)
        case .stopped(let words): CollectionJobStatus(words: words, needsYou: false)
        }
    }

    /// What was ticked on the sheet for the sites, and what was unticked there.
    struct SiteAnswer: Sendable {
        var allowed: Set<String> = []
        var declined: Set<String> = []
    }

    func note(_ words: String) { if !notes.contains(words) { notes.append(words) } }

    func begin(_ kind: Kind, _ id: ItemCollection.ID) {
        clear()
        self.kind = kind
        collectionID = id
    }

    /// The sites ticked, or none to go on without.
    func choose(_ sites: SiteAnswer) {
        let waiting = answer
        answer = nil
        waiting?.resume(returning: sites)
    }

    /// Stops looking. What was found so far is put up to look through.
    func stop() {
        switch stage {
        case .working, .sites: break
        default: return
        }
        isStopping = true
        work?.cancel()
        choose(SiteAnswer())
    }

    /// Everything goes: discarded, or Inglenook has locked.
    func clear() {
        run += 1
        work?.cancel()
        work = nil
        choose(SiteAnswer())
        stage = .idle
        collectionID = nil
        review = nil
        pictures = [:]
        choicePictures = [:]
        range = RangeList(range: "")
        lists = []
        rangeSite = nil
        read = []
        searched = []
        held = []
        searchProblem = nil
        again = nil
        notes = []
        webSearchNeed = nil
        trying = nil
        isStopping = false
        before = nil
        after = nil
        away = nil
        name = ""
        given = nil
        clearNames = nil
        isPaused = false
        pages = [:]
        leads = [:]
        lines = [:]
        refused = []
    }

    // MARK: Looking through it

    func setOn(_ on: Bool, _ id: CollectionItem.ID) { review?.setOn(on, for: id) }

    func removePicture(of id: CollectionItem.ID) {
        pictures[id] = nil
        review?.setPicture(false, for: id)
    }

    func hasAnother(for id: CollectionItem.ID) -> Bool { leads[id]?.isEmpty == false }
}

/// How a job stands, for whoever started it.
struct CollectionJobStatus: Equatable {
    let words: String
    /// Its sheet (`CollectionJobSheet`) has something to answer or look through.
    let needsYou: Bool
}

extension AppModel {
    // MARK: Starting it

    /// Finds a picture for each thing in a collection that has none, for the conversation or a button. Returns
    /// when it is done or waits for the person, with a few words: "Found 14 of 18. Look through them." With
    /// `needsYou`, open `CollectionJobSheet`. `collectionJob.status` says how it is going meanwhile.
    @discardableResult
    func findPictures(for collection: ItemCollection.ID, only: Set<CollectionItem.ID>? = nil) async -> CollectionJobStatus {
        await runToTheEnd(.pictures(only: only), for: collection)
    }

    /// Fixes a collection, or fills in an empty one: the same, with the names, the rest of the range and the
    /// makers' numbers as well.
    @discardableResult
    func fixCollection(_ collection: ItemCollection.ID) async -> CollectionJobStatus {
        await runToTheEnd(.fix, for: collection)
    }

    private func runToTheEnd(_ kind: CollectionJob.Kind, for id: ItemCollection.ID) async -> CollectionJobStatus {
        guard state == .unlocked else { return CollectionJobStatus(words: "Unlock Inglenook first.", needsYou: false) }
        guard startCollectionJob(kind, for: id) else {
            return CollectionJobStatus(words: collectionJob.isBusy ? "Inglenook is still busy with another collection. Look through that first." : "That collection has gone.",
                                       needsYou: collectionJob.isBusy)
        }
        // A brain off the device may have to be agreed to first, on the sheet.
        while collectionJob.collectionID == id, collectionJob.isWorking {
            if consentRequest?.origin == .inPlace { return CollectionJobStatus(words: "Check what is sent first.", needsYou: true) }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { break }
        }
        return collectionJob.status
    }

    /// What Fix needs before it can change a collection: Profiles at Read and write, as any brain's change to one does.
    var mayFixCollections: Bool { brainAvailable(for: .ask) && vault.policy.allows(.write, on: .profiles) }

    /// Starts one, or carries on with the one this collection has. False when another collection has one that
    /// isn't done with.
    /// - Parameter withoutPictures: Fix was asked to go on with Product pictures off.
    @discardableResult
    func startCollectionJob(_ kind: CollectionJob.Kind, for id: ItemCollection.ID, withoutPictures: Bool = false) -> Bool {
        let job = collectionJob
        guard state == .unlocked, let collection = vault.collections.collections.first(where: { $0.id == id }) else { return false }
        if job.isBusy { return job.collectionID == id }
        dropCollectionResult()
        job.begin(kind, id)
        guard kind != .fix || mayFixCollections, withoutPictures || vault.productPicturesOn else {
            job.stage = .setUp
            return true
        }
        job.range = RangeList(range: CollectionSearch.range(of: collection, isClear: collectionWordsAreClear) ?? collection.name)
        let run = job.run
        job.stage = .working(kind == .fix ? .range : .pages(0, of: 0))
        job.work = Task { await self.lookAway(collection, run: run) { await self.runCollectionJob(collection, run: run) } }
        return true
    }

    /// Still the one, and Inglenook open or the job carried on without it.
    func isCurrent(_ run: Int) -> Bool { collectionJob.run == run && collectionJobGoesOn }

    /// Before a job looks for this many things, the first time and each time it looks again. False when it goes no
    /// further: it has paused for a lock, or says why with whatever it had found.
    /// - Parameter things: how many to search the web for. Nil when there is nothing left to search for, so nothing to agree.
    func mayLookUp(_ things: Int?, run: Int) async -> Bool {
        let job = collectionJob
        guard isCurrent(run) else { return false }
        // Its turn came after a lock: what it may cost is agreed with the person here, so it waits for them.
        guard state == .unlocked else {
            job.isPaused = true
            return false
        }
        // Many searches, so roughly what it will cost is said first when that is more than one question may.
        guard let things, webSearchProblem == nil else { return true }
        job.isAgreeing = true
        defer { job.isAgreeing = false }
        do {
            try await agreeCost(brain(for: .ask), CostEstimate.collection(things: things, upTo: vault.searchLimits.allowance(on: Date())))
            return isCurrent(run)
        } catch {
            guard isCurrent(run) else { return false }
            guard state == .unlocked else {
                job.isPaused = true
                return false
            }
            job.note(error.localizedDescription)
            endLooking()
            return false
        }
    }

    private func runCollectionJob(_ collection: ItemCollection, run: Int) async {
        let job = collectionJob
        let things = job.kind == .fix ? collection.items.count : collection.items.count { $0.picture == nil }
        guard await mayLookUp(things, run: run) else { return }
        switch job.kind {
        case .fix: await findRange(of: collection, run: run)
        case .pictures(let only): job.review = CollectionReview(picturesFor: collection, only: only)
        case .prices(let only): job.review = CollectionReview(pricesFor: collection, only: only)
        }
        guard isCurrent(run), !job.isPaused else { return }
        // Neither the web nor an AI could say what the range is: the pictures are still worth finding.
        if job.review == nil { job.review = CollectionReview(picturesFor: collection) }
        if !Task.isCancelled { await findForJob(collection, run: run) }
        // Locked or thrown away meanwhile: nothing more of it is kept.
        guard isCurrent(run) else { return }
        endLooking()
    }

    /// Puts up what was found, each thing with its picture or why it has none.
    func endLooking() {
        let job = collectionJob
        job.isStopping = false
        job.again = nil
        guard let review = job.review, !review.isEmpty else {
            job.stage = .stopped(job.notes.first ?? job.webSearchNeed ?? job.review?.statusWords ?? "Nothing was found.")
            return
        }
        job.stage = .review
    }

    // MARK: The range and the names

    private func findRange(of collection: ItemCollection, run: Int) async {
        let job = collectionJob, webSearchProblem = collectionSearchProblem
        if let problem = webSearchProblem {
            job.webSearchNeed = problem
        } else if let range = rangeToLookUp(of: collection) {
            let (asked, held, _) = askableNames(collection.items.map { ($0.id, $0.name, $0.code) })
            job.held = Set(held)
            do {
                let kind = jobVault.brain(for: .ask).kind
                let reply = try await searchForCollection(CollectionSearch.rangeWords(range, asked), instructions: CollectionSearch.rangeInstructions,
                                                          maxTokens: CollectionSearch.rangeTokens)
                guard isCurrent(run) else { return }
                let finds = CollectionSearch.finds(from: reply, asked: asked, quotesPages: kind == .claude)
                if !finds.isEmpty || !finds.lists.isEmpty {
                    let review = CollectionReview(collection, finds: finds)
                    job.review = review
                    job.stage = .working(.names(review.rows.count))
                    // The range's own list, to set each rough name against.
                    job.range.add(finds)
                    job.lists = finds.allLists
                    job.rangeSite = finds.site
                    return
                }
                job.note("The web search found no page that lists this range.")
            } catch {
                guard isCurrent(run) else { return }
                if Task.isCancelled { return }
                job.note(searchWords(for: error))
            }
        } else {
            job.note("The collection's name may hold somebody's name, so it wasn't looked up on the web. Call it by the range's name and Inglenook can.")
        }
        guard !Task.isCancelled else { return }
        await fixFromMemory(collection, run: run)
    }

    /// What the brain remembers, when the web can't say: the same question Fix has always asked, with what it
    /// proposes taken into the review in place of a card of its own.
    private func fixFromMemory(_ collection: ItemCollection, run: Int) async {
        let job = collectionJob, settings = brain(for: .ask)
        // What an AI remembers is asked with the family's own settings, which are locked away.
        guard state == .unlocked else { return job.isPaused = true }
        do {
            let result = try await ask(CollectionBuild.fixPrompt(collection), feature: .ask, using: settings, consentFrom: .inPlace,
                                       mustConfirm: true, ownThreadSawOthers: false, costing: .collections)
            guard isCurrent(run) else { return }
            let proposed = pending.filter { result.proposed.contains($0.id) }
            for item in proposed { skip(item) }
            guard let action = proposed.first(where: { $0.action.tool == CollectionBuild.tool })?.action else {
                return job.note(result.refused.first ?? "\(settings.kind.noun.capitalisedFirst) had nothing to put right or add.")
            }
            // For this collection, whatever name came back with it.
            let build = try CollectionBuild(from: action.arguments.merging(["name": collection.name]) { $1 }, profiles: vault.profiles)
            let review = CollectionReview(collection, build: build, from: settings.kind.noun)
            job.review = review
            // What it remembers of the range is a list too, if not one to trust as far.
            for name in build.all + build.fixes.map(\.now) { job.range.add(RangeEntry(name: name)) }
            job.stage = .working(.names(review.rows.count))
        } catch is LockedMeanwhile {
            job.isPaused = true
        } catch let problem as CollectionBuild.Problem {
            job.note("\(settings.kind.noun.capitalisedFirst) \(problem.reason).")
        } catch {
            guard isCurrent(run), !Task.isCancelled else { return }
            job.note(error is ConsentError ? error.localizedDescription : BrainRouting.reason(error, brain: settings))
        }
    }

    /// Whether a thing's name may be looked up: not when it has somebody's name, a contact detail or a place of the
    /// family's own in it (`Vault.productWordsAreClear`). They go as they are or not at all (rule 8).
    var collectionWordsAreClear: (String) -> Bool {
        guard state == .unlocked else { return { _ in false } }
        return vault.productWordsAreClear()
    }

    /// The range's name, when it may be looked up. Locked, as it was found to be at the lock.
    func rangeToLookUp(of collection: ItemCollection) -> String? {
        state == .unlocked ? CollectionSearch.range(of: collection, isClear: collectionWordsAreClear) : collectionJob.clearNames?.range
    }

    /// The things that may be asked about, those whose names stay here, and, locked, those nobody has looked over yet.
    func askableNames(_ items: [(id: CollectionItem.ID, name: String, code: ProductCode?)])
        -> (asked: [CollectionSearch.Asked], held: [CollectionItem.ID], later: [CollectionItem.ID]) {
        guard state == .unlocked else { return collectionJob.clearNames?.askable(items) ?? ([], [], items.map(\.id)) }
        let (asked, held) = CollectionSearch.askable(items, isClear: collectionWordsAreClear)
        return (asked, held, [])
    }

    /// Why a collection's searches can't run now, or nil. Locked, by what the job was handed.
    var collectionSearchProblem: String? {
        let vault = jobVault, kind = vault.brain(for: .ask).kind
        return WebSearch.problem(vault.searchLimits, brain: kind, on: vault.webSearchOn, hasKey: vault.brainKey(for: kind) != nil)
    }

    /// One web search for a collection: the same switch, brain, key, caps, guard and Sent log as in the conversation.
    func searchForCollection(_ search: CleanSearch, instructions: String, maxTokens: Int) async throws -> WebSearch.Reply {
        let ask = jobVault.brain(for: .ask), kind = ask.kind
        #if DEBUG
        // No network in UI tests: an invented reply, read as a real one is, with the line a real search has.
        if isUITest {
            let reply = try CollectionJobSeed.reply(to: search)
            return try await logged(EgressRecord(host: WebSearch.host(kind) ?? kind.name, purpose: CollectionSearch.purpose, sources: [.webSearch],
                                                 bytesSent: search.text.utf8.count, sentText: search.text)) { reply }
        }
        #endif
        let mark = openMark
        var searches = 0
        defer { countSearches(searches) }
        var paused: [[String: Any]]?
        var whole: WebSearch.Reply?
        for _ in 0...PriceCheck.maxContinuations {
            // Built afresh each time from the settings as they are now, so switching web search off stops the next send.
            let vault = jobVault
            var request = try WebSearch.request(vault.webSearch, brain: ask, on: vault.webSearchOn, apiKey: vault.brainKey(for: kind), search: search,
                                                searches: max(vault.searchLimits.allowance(on: Date()) - searches, 0), paused: paused,
                                                instructions: instructions, maxTokens: maxTokens)
            // A range has many lines to write.
            request.timeoutInterval = 240
            let line = EgressRecord(host: request.url?.host ?? kind.name, purpose: CollectionSearch.purpose, sources: [.webSearch],
                                    bytesSent: request.httpBody?.count ?? 0, sentText: search.text)
            let ready = request
            let sent = try await logged(line) {
                try await counted(ready, networkGuard: vault.webSearchGuard(searchingWith: kind), for: .collections)
            }
            guard isStillLooking(since: mark) else { throw LockedMeanwhile() }
            let read = try WebSearch.reply(from: sent.data, kind: kind)
            searches += read.searches
            paused = read.paused
            whole = whole.map { $0.carriedOn(by: read) } ?? read
            if paused == nil { break }
        }
        guard let whole else { throw BrainError.unreadableResponse("no reply") }
        return whole
    }

    func searchWords(for error: Error) -> String {
        let kind = jobVault.brain(for: .ask).kind, name = WebSearch.searcher(kind) ?? kind.name
        if error is WebSearch.Refusal || error is NetworkGuardError { return collectionSearchProblem ?? "The web search was switched off, so nothing more was sent." }
        if let stopped = error as? FamilyKeyStopped { return stopped.localizedDescription }
        if case .provider(let status, _)? = error as? BrainError {
            return status == 401 || status == 403 ? "\(name) refused the key. Check it in Settings, AI." : "\(name)'s web search answered with an error (\(status))."
        }
        return "A web search didn't finish."
    }

    // MARK: One request

    /// A page of a site that was agreed to, following it only to another address of the same site.
    func readPage(_ page: URL, run: Int) async throws -> ShopPage {
        var at = page
        for _ in 0...ShopAddress.mostRedirects {
            let vault = jobVault
            let got = try await fetchForPicture(ShopAddress.request(page: at), networkGuard: vault.pictureGuard(forPage: at), purpose: "Product page",
                                                atMost: ShopPage.mostBytes, run: run)
            guard let place = got.movedTo else {
                // What came of a longer page is read: its picture is named near the top.
                guard got.kind?.lowercased().contains("html") == true else { throw PictureLookUp.Problem.unreadable }
                let data = got.data, address = at
                return await Task.detached(priority: .userInitiated) { ShopPage(data, at: address) }.value
            }
            guard let next = ShopAddress.next(place, from: at) else {
                // The same shop's site in another country, say: it has a name of its own to agree to.
                if let elsewhere = ShopAddress.elsewhere(place, from: at) { throw MovedElsewhere(to: elsewhere) }
                throw PictureLookUp.Problem.unreadable
            }
            at = next
        }
        throw PictureLookUp.Problem.unreadable
    }

    /// A page is at another site now.
    struct MovedElsewhere: Error { let to: URL }

    func picture(_ lead: PictureLead, run: Int) async throws -> Data {
        var at = lead.picture
        for _ in 0...ShopAddress.mostRedirects {
            let vault = jobVault
            let got = try await fetchForPicture(ShopAddress.request(picture: at), networkGuard: vault.pictureGuard(forPicture: at, on: lead.page),
                                                purpose: "Picture download", atMost: ShopPicture.mostBytes, run: run)
            guard let place = got.movedTo else {
                guard !got.wasCut else { throw PictureLookUp.Problem.unreadable }
                return got.data
            }
            guard let next = ShopAddress.next(place, from: at) else { throw PictureLookUp.Problem.unreadable }
            at = next
        }
        throw PictureLookUp.Problem.unreadable
    }

    /// Every request of a job for a page or a picture: checked by the guard, no sooner than a second after the
    /// last to the same host, and counted in the Sent log before it goes.
    func fetchForPicture(_ request: URLRequest, networkGuard: NetworkGuard, purpose: String, atMost: Int, run: Int) async throws -> GuardedHTTP.Fetched {
        let job = collectionJob
        guard let url = request.url, let host = url.host?.lowercased() else { throw NetworkGuardError.noHost }
        try networkGuard.check(url)
        if !isUITest, let last = job.asked[host] {
            let wait = 1 - Date().timeIntervalSince(last)
            if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
        }
        try Task.checkCancellation()
        guard isCurrent(run) else { throw LockedMeanwhile() }
        let line = job.lines[host] ?? UUID(), send = UUID()
        job.lines[host] = line
        let bytes = url.absoluteString.utf8.count
        if state == .unlocked {
            update { $0.countPictureFetch(line, host: host, purpose: purpose, send: send, bytes: bytes) }
        } else {
            awayWork.seal(.fetched(run: line, host: host, purpose: purpose, send: send, bytes: bytes, at: Date()))
        }
        reportCollectionJob()
        do {
            let got: GuardedHTTP.Fetched
            #if DEBUG
            // No network in UI tests: invented pages and drawn pictures, read as real ones are.
            if isUITest {
                got = try CollectionJobSeed.fetch(url)
            } else {
                got = try await GuardedHTTP.fetch(request, networkGuard: networkGuard, atMost: atMost)
            }
            #else
            got = try await GuardedHTTP.fetch(request, networkGuard: networkGuard, atMost: atMost)
            #endif
            job.asked[host] = Date()
            finishSend(send, .answered)
            return got
        } catch {
            job.asked[host] = Date()
            finishSend(send, SendOutcome.of(error))
            throw error
        }
    }

    /// The picture drawn again on this device, no larger than any other here and free of whatever else the file
    /// carried. Nil when it isn't a picture, or has more pixels than one should.
    nonisolated static func smallPicture(_ data: Data) async -> Data? {
        guard ShopPicture.isOne(data) else { return nil }
        return await Task.detached(priority: .userInitiated) { () -> Data? in
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = facts[kCGImagePropertyPixelWidth] as? Int, let height = facts[kCGImagePropertyPixelHeight] as? Int,
                  // Smaller than this is a badge or a counter, not a picture of something.
                  (80...ShopPicture.mostSide).contains(width), (80...ShopPicture.mostSide).contains(height) else { return nil }
            return PictureSizing.jpeg(from: data, longestSide: SealedPicture.longestSide)
        }.value
    }

    // MARK: The one tap, and the one Undo

    /// Makes what is ticked so: names, new things, numbers and pictures together.
    func addCollectionJob() async {
        let job = collectionJob
        guard state == .unlocked, case .review = job.stage, let review = job.review, review.confirmWords != nil, let id = job.collectionID,
              let collection = vault.collections.collections.first(where: { $0.id == id }) else { return }
        // Names and new things are a brain's proposal, whichever way they came, so they pass the same check (rule 4).
        if review.changesNames {
            let proposer: Proposer = brain(for: .ask).kind == .onDevice ? .onDeviceBrain : .cloudBrain
            if case .denied(let why) = ActionValidator.decide(review.action(for: collection), policy: vault.policy, from: proposer) {
                return job.note("Nothing was added: \(why).")
            }
        }
        job.stage = .adding
        let ticked = Set(review.rows.filter { $0.isOn && $0.hasFoundPicture }.map(\.id))
        do {
            guard let before = try await addPictures(job.pictures.filter { ticked.contains($0.key) }, to: id, with: { review.apply(to: &$0) }) else {
                if state == .unlocked { job.stage = .stopped("That collection has gone.") }
                return
            }
            job.before = before
            job.after = vault.collections.collections.first { $0.id == id }
            job.pictures = [:]
            job.choicePictures = [:]
            job.stage = .added(review.doneWords)
            dropCollectionResult()
        } catch {
            job.stage = .review
            job.note("The pictures couldn't be saved, so nothing was added. \(error.localizedDescription)")
        }
    }

    /// Undo is there until something else in the collection changes, so it takes back only this.
    var canUndoCollectionJob: Bool {
        guard let after = collectionJob.after, collectionJob.before != nil else { return false }
        return vault.collections.collections.first { $0.id == after.id } == after
    }

    func undoCollectionJob() {
        guard canUndoCollectionJob, let before = collectionJob.before else { return }
        update { $0.collections.update(before) }
        collectionJob.before = nil
        collectionJob.after = nil
        collectionJob.stage = .stopped("Put back as it was.")
    }
}
