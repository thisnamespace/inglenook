import CoreGraphics
import Foundation
import ImageIO
import InglenookCore

// Fix and Find pictures, one job (Michael, 30 Dec 2026): work out the range and look it up on the web, put the
// names right, add the rest with their makers' numbers, find a picture of each, and show it all once to look
// through. Nothing in the collection changes before that one tap. Each send goes the way the parts it is made of
// always do: web search with its shield, caps and guard, and a page or a picture only from a site agreed to by
// name, through `GuardedHTTP` and a guard for that one host. It is all in the Sent log (rules 1, 2 and 4).

/// The job under way, kept while its sheet is closed, and gone as Inglenook locks. In memory only.
@MainActor @Observable
final class CollectionJob {
    enum Kind: Equatable {
        /// Names, the rest of the range, numbers and pictures.
        case fix
        /// Pictures only, for everything with none or for these.
        case pictures(only: Set<CollectionItem.ID>?)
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

    fileprivate(set) var stage = Stage.idle
    fileprivate(set) var kind = Kind.fix
    fileprivate(set) var collectionID: ItemCollection.ID?
    fileprivate(set) var review: CollectionReview?
    /// The pictures found, small and drawn again on this device, by the thing each is of.
    fileprivate(set) var pictures: [CollectionItem.ID: AppModel.NewPicture] = [:]
    /// What didn't go as hoped, said plainly in the review.
    fileprivate(set) var notes: [String] = []
    /// Why the web couldn't be searched, when that is something to switch on.
    fileprivate(set) var webSearchNeed: String?
    /// The thing another picture is being looked for.
    fileprivate(set) var trying: CollectionItem.ID?
    /// Stop was tapped, and it is putting together what it has.
    fileprivate(set) var isStopping = false
    /// The collection before and after Add, for the one Undo.
    fileprivate(set) var before: ItemCollection?
    fileprivate(set) var after: ItemCollection?

    /// The pages found for each thing, best first.
    @ObservationIgnored fileprivate var pages: [CollectionItem.ID: [URL]] = [:]
    /// More pictures to try for each thing, best first.
    @ObservationIgnored fileprivate var leads: [CollectionItem.ID: [PictureLead]] = [:]
    @ObservationIgnored fileprivate var work: Task<Void, Never>?
    @ObservationIgnored fileprivate var answer: CheckedContinuation<Set<String>, Never>?
    /// Which run is the latest, so a stopped one that ends late changes nothing.
    @ObservationIgnored fileprivate var run = 0
    /// This run's line in the Sent log for each host.
    @ObservationIgnored fileprivate var lines: [String: UUID] = [:]
    /// When each host was last asked, so none is asked faster than a person would.
    @ObservationIgnored fileprivate var asked: [String: Date] = [:]
    /// When the last barcodes were looked up. Kept from run to run: the limit is by the minute.
    @ObservationIgnored fileprivate var lookedUp: [Date] = []
    /// Hosts that said no in this run.
    @ObservationIgnored fileprivate var refused: Set<String> = []

    /// True until it is done with: it is working, or waits to be looked through.
    var isBusy: Bool {
        switch stage {
        case .working, .sites, .review, .adding: true
        case .idle, .setUp, .added, .stopped: false
        }
    }

    var isWorking: Bool { if case .working = stage { true } else { false } }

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

    fileprivate func note(_ words: String) { if !notes.contains(words) { notes.append(words) } }

    fileprivate func begin(_ kind: Kind, _ id: ItemCollection.ID) {
        clear()
        self.kind = kind
        collectionID = id
    }

    /// The sites ticked, or none to go on without.
    func choose(_ sites: Set<String>) {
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
        choose([])
    }

    /// Everything goes: discarded, or Inglenook has locked.
    func clear() {
        run += 1
        work?.cancel()
        work = nil
        choose([])
        stage = .idle
        collectionID = nil
        review = nil
        pictures = [:]
        notes = []
        webSearchNeed = nil
        trying = nil
        isStopping = false
        before = nil
        after = nil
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
        job.begin(kind, id)
        guard kind != .fix || mayFixCollections, withoutPictures || vault.productPicturesOn else {
            job.stage = .setUp
            return true
        }
        let run = job.run, bare = collection.items.count { $0.picture == nil }
        let first: CollectionStep = kind == .fix ? .range : .pictures(0, of: bare)
        job.stage = .working(first)
        job.work = Task { await self.runCollectionJob(collection, run: run) }
        return true
    }

    private func isCurrent(_ run: Int) -> Bool { state == .unlocked && collectionJob.run == run }

    private func runCollectionJob(_ collection: ItemCollection, run: Int) async {
        let job = collectionJob
        // Many searches, so roughly what it will cost is said first when that is more than one question may.
        if webSearchProblem == nil {
            do {
                let things = job.kind == .fix ? collection.items.count : collection.items.count { $0.picture == nil }
                try await agreeCost(brain(for: .ask), CostEstimate.collection(things: things, upTo: vault.searchLimits.allowance(on: Date())))
            } catch {
                guard isCurrent(run) else { return }
                job.stage = .stopped(error.localizedDescription)
                return
            }
            guard isCurrent(run) else { return }
        }
        switch job.kind {
        case .fix: await findRange(of: collection, run: run)
        case .pictures(let only): job.review = CollectionReview(picturesFor: collection, only: only)
        }
        guard isCurrent(run) else { return }
        // Neither the web nor an AI could say what the range is: the pictures are still worth finding.
        if job.review == nil { job.review = CollectionReview(picturesFor: collection) }
        if !Task.isCancelled, vault.productPicturesOn { await findJobPictures(collection, run: run) }
        // Locked or thrown away meanwhile: nothing of it is kept.
        guard isCurrent(run) else { return }
        job.isStopping = false
        guard let review = job.review, !review.isEmpty else {
            job.stage = .stopped(job.notes.first ?? job.webSearchNeed ?? job.review?.statusWords ?? "Nothing was found.")
            return
        }
        job.stage = .review
    }

    // MARK: The range and the names

    private func findRange(of collection: ItemCollection, run: Int) async {
        let job = collectionJob
        if let problem = webSearchProblem {
            job.webSearchNeed = problem
        } else if let range = CollectionSearch.range(of: collection, isClear: collectionWordsAreClear) {
            let (asked, held) = CollectionSearch.askable(collection.items.map { ($0.id, $0.name, $0.code) }, isClear: collectionWordsAreClear)
            noteHeld(held.count)
            do {
                let kind = brain(for: .ask).kind
                let reply = try await searchForCollection(CollectionSearch.rangeWords(range, asked), instructions: CollectionSearch.rangeInstructions,
                                                          maxTokens: CollectionSearch.rangeTokens)
                guard isCurrent(run) else { return }
                let finds = CollectionSearch.finds(from: reply, asked: asked, quotesPages: kind == .claude)
                if !finds.isEmpty {
                    let review = CollectionReview(collection, finds: finds)
                    job.review = review
                    job.stage = .working(.names(review.rows.count))
                    for (id, found) in finds.known { job.pages[id] = [found.page] }
                    // A new thing by its name: it had no id when it was found.
                    for row in review.rows where row.isNew {
                        if let page = finds.others.first(where: { CollectionItem(name: $0.name).name == row.name })?.page { job.pages[row.id] = [page] }
                    }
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
            job.stage = .working(.names(review.rows.count))
        } catch let problem as CollectionBuild.Problem {
            job.note("\(settings.kind.noun.capitalisedFirst) \(problem.reason).")
        } catch {
            guard isCurrent(run), !Task.isCancelled else { return }
            job.note(error is ConsentError ? error.localizedDescription : BrainRouting.reason(error, brain: settings))
        }
    }

    /// Whether plain code finds nothing private in these words: no name in the family, no contact detail and
    /// nothing else the shield takes out. They go as they are or not at all (rule 8).
    private var collectionWordsAreClear: (String) -> Bool {
        let now = Date(), shield = vault.appShield(now: now), people = vault.webSearchPeople(query: ""), places = vault.webSearchPlaces
        let placeWords = vault.webSearchPlaceWords
        return { words in shield.leavesAlone(words) && SearchShield.check(words, people: people, places: places, now: now, placeWords: placeWords).isEmpty }
    }

    private func noteHeld(_ count: Int) {
        guard count > 0 else { return }
        collectionJob.note("\(count) \(count == 1 ? "name" : "names") may be somebody's or say something private, so \(count == 1 ? "it wasn't" : "they weren't") looked up.")
    }

    /// One web search for a collection: the same switch, brain, key, caps, guard and Sent log as in the conversation.
    private func searchForCollection(_ search: CleanSearch, instructions: String, maxTokens: Int) async throws -> WebSearch.Reply {
        let ask = brain(for: .ask), kind = ask.kind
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
            guard stillOpen(mark) else { throw LockedMeanwhile() }
            let read = try WebSearch.reply(from: sent.data, kind: kind)
            searches += read.searches
            paused = read.paused
            whole = whole.map { $0.carriedOn(by: read) } ?? read
            if paused == nil { break }
        }
        guard let whole else { throw BrainError.unreadableResponse("no reply") }
        return whole
    }

    private func searchWords(for error: Error) -> String {
        let name = WebSearch.searcher(brain(for: .ask).kind) ?? brain(for: .ask).kind.name
        if error is WebSearch.Refusal || error is NetworkGuardError { return webSearchProblem ?? "The web search was switched off, so nothing more was sent." }
        if case .provider(let status, _)? = error as? BrainError {
            return status == 401 || status == 403 ? "\(name) refused the key. Check it in Settings, Brain." : "\(name)'s web search answered with an error (\(status))."
        }
        return "A web search didn't finish."
    }

    // MARK: The pictures

    private func findJobPictures(_ collection: ItemCollection, run: Int) async {
        let job = collectionJob
        guard let wanting = job.review?.rows.filter(\.needsPicture), !wanting.isEmpty else { return }
        await lookUpBarcodes(wanting, run: run)
        guard isCurrent(run), !Task.isCancelled else { return }
        await findPages(collection, run: run)
        guard isCurrent(run), !Task.isCancelled else { return }
        await askAboutSites(run: run)
        guard isCurrent(run), !Task.isCancelled else { return }
        await readPages(collection, run: run)
        guard isCurrent(run), !Task.isCancelled else { return }
        await takePictures(run: run)
    }

    /// The things with no picture yet, found or their own.
    private var bareRows: [CollectionReview.Row] { collectionJob.review?.rows.filter { $0.needsPicture && !$0.hasFoundPicture } ?? [] }

    /// By barcode first: it is surest, and says nothing but the barcode.
    private func lookUpBarcodes(_ wanting: [CollectionReview.Row], run: Int) async {
        let job = collectionJob
        let coded = wanting.compactMap { row in row.before?.pictureCode.map { (id: row.id, code: $0) } }.prefix(PictureLookUp.mostInARun)
        for (place, one) in coded.enumerated() {
            job.stage = .working(.pictures(place, of: wanting.count))
            guard let request = PictureLookUp.request(for: one.code), !job.refused.contains(PictureLookUp.host) else { continue }
            do {
                let wait = PictureLookUp.wait(after: job.lookedUp)
                if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
                guard isCurrent(run) else { return }
                job.lookedUp = Array(job.lookedUp.suffix(PictureLookUp.perMinute)) + [Date()]
                let reply = try await fetchForPicture(request, networkGuard: vault.networkGuard, purpose: "Picture look-up", atMost: 1_000_000, run: run)
                guard let url = try PictureLookUp.picture(from: reply.data, for: one.code) else { continue }
                let got = try await fetchForPicture(ShopAddress.request(picture: url), networkGuard: vault.networkGuard, purpose: "Picture download",
                                                    atMost: ShopPicture.mostBytes, run: run)
                guard let small = await Self.smallPicture(got.data), isCurrent(run) else { continue }
                job.pictures[one.id] = NewPicture(jpeg: small, picture: ItemPicture(from: .openProductsFacts, added: Date(), barcode: one.code.value))
                job.review?.setPicture(true, for: one.id)
            } catch {
                guard isCurrent(run), !Task.isCancelled else { return }
                noteRefusal(error, by: PictureLookUp.host, called: PictureLookUp.name)
            }
        }
    }

    /// The page of each thing the range didn't already give one for, ten to a search.
    private func findPages(_ collection: ItemCollection, run: Int) async {
        let job = collectionJob
        let bare = bareRows
        // A page given for several things is a list. It is read, and each still needs a page of its own.
        var uses: [URL: Int] = [:]
        for page in job.pages.values.compactMap(\.first) { uses[page, default: 0] += 1 }
        let needing = bare.filter { row in job.pages[row.id]?.contains { uses[$0] == 1 } != true }
        guard !needing.isEmpty else { return }
        if let problem = webSearchProblem {
            job.webSearchNeed = problem
            return
        }
        let (asked, held) = CollectionSearch.askable(needing.map { ($0.id, $0.name, $0.code) }, isClear: collectionWordsAreClear)
        // Already said, when the names were looked up.
        if job.kind != .fix { noteHeld(held.count) }
        let range = CollectionSearch.range(of: collection, isClear: collectionWordsAreClear)
        for start in stride(from: 0, to: asked.count, by: CollectionSearch.pageBatch) {
            job.stage = .working(.pages(start, of: asked.count))
            // Today's searches ran out part-way: the rest go on with what there is.
            if let problem = webSearchProblem {
                job.note("\(problem) \(asked.count - start) \(asked.count - start == 1 ? "thing wasn't" : "things weren't") looked up.")
                return
            }
            let batch = Array(asked[start..<min(start + CollectionSearch.pageBatch, asked.count)])
            do {
                let reply = try await searchForCollection(CollectionSearch.pageWords(range, batch), instructions: CollectionSearch.pageInstructions,
                                                          maxTokens: CollectionSearch.pageTokens)
                guard isCurrent(run) else { return }
                for (id, pages) in CollectionSearch.pages(from: reply, asked: batch) {
                    let had = job.pages[id] ?? []
                    job.pages[id] = pages + had.filter { !pages.contains($0) }
                }
            } catch {
                guard isCurrent(run), !Task.isCancelled else { return }
                job.note(searchWords(for: error))
                // A key it refused is refused the next time too.
                if case .provider(let status, _)? = error as? BrainError, status == 401 || status == 403 { return }
            }
        }
    }

    /// One sheet for the sites not agreed to yet, each asked about once.
    private func askAboutSites(run: Int) async {
        let job = collectionJob
        let bare = Set(bareRows.map(\.id)), offers = vault.pictureSites.offers(for: job.pages.filter { bare.contains($0.key) })
        guard !offers.isEmpty else { return }
        let chosen: Set<String> = await withCheckedContinuation { answer in
            job.answer = answer
            job.stage = .sites(offers)
        }
        // Stopped is no answer, so they are asked about again next time.
        guard isCurrent(run), !Task.isCancelled else { return }
        update { vault in offers.forEach { vault.pictureSites.set($0.site, allowed: chosen.contains($0.site)) } }
        if chosen.isEmpty { job.note("No site was chosen, so none was asked for a picture. You can change that in Settings, Connections, Product pictures.") }
    }

    /// Reads each agreed page once, one after another, for the pictures and numbers it gives.
    private func readPages(_ collection: ItemCollection, run: Int) async {
        let job = collectionJob, order = bareRows.map(\.id)
        let stops = vault.pictureSites.stops(for: job.pages.filter { order.contains($0.key) }, in: order)
        var found: [CollectionItem.ID: [PictureLead]] = [:]
        for (place, stop) in stops.enumerated() {
            job.stage = .working(.reading(place, of: stops.count))
            // One of a thing's pages is enough, and a site that said no isn't asked again.
            guard !job.refused.contains(stop.site), stop.things.contains(where: { found[$0]?.isEmpty != false }) else { continue }
            do {
                let page = try await readPage(stop.page, run: run)
                guard isCurrent(run) else { return }
                for id in stop.things {
                    // Matched by its own number and never by one the search has only just given: where the page
                    // says another, that one goes.
                    guard let row = job.review?.rows.first(where: { $0.id == id }),
                          let match = page.match(row.name, code: row.before?.code, barcode: row.before?.barcode, range: collection.name, alone: stop.things.count == 1) else { continue }
                    found[id, default: []] += match.pictures.map { PictureLead(picture: $0, page: stop.page) }
                    if job.kind == .fix, let number = match.number { job.review?.setNumber(number, for: id) }
                }
            } catch {
                guard isCurrent(run), !Task.isCancelled else { return }
                noteRefusal(error, by: stop.site, called: stop.site)
            }
        }
        job.leads = PictureLead.withoutShared(found)
    }

    /// The first picture of each that can be had, in the order they are listed.
    private func takePictures(run: Int) async {
        let job = collectionJob, bare = bareRows
        let had = job.review?.picturesFound ?? 0
        var got = had
        for row in bare {
            job.stage = .working(.pictures(got, of: had + bare.count))
            if await takeNextPicture(for: row.id, run: run) { got += 1 }
            guard isCurrent(run), !Task.isCancelled else { return }
        }
    }

    /// Goes down a thing's list until one is a picture. False when none is.
    private func takeNextPicture(for id: CollectionItem.ID, run: Int) async -> Bool {
        let job = collectionJob
        while isCurrent(run), let lead = job.leads[id]?.first {
            job.leads[id]?.removeFirst()
            let host = lead.picture.host?.lowercased() ?? ""
            guard !job.refused.contains(host) else { continue }
            do {
                let data = try await picture(lead, run: run)
                guard let small = await Self.smallPicture(data) else { continue }
                guard isCurrent(run) else { return false }
                job.pictures[id] = NewPicture(jpeg: small, picture: ItemPicture(from: .productPage, added: Date(), site: ShopAddress.site(of: lead.page)))
                job.review?.setPicture(true, for: id)
                return true
            } catch {
                guard isCurrent(run), !Task.isCancelled else { return false }
                noteRefusal(error, by: host, called: host)
            }
        }
        return false
    }

    /// The next picture of one thing, from the review. The one it has stays until another comes.
    func tryAnotherPicture(for id: CollectionItem.ID) {
        let job = collectionJob
        guard case .review = job.stage, job.trying == nil else { return }
        let run = job.run
        job.trying = id
        Task {
            let got = await takeNextPicture(for: id, run: run)
            guard isCurrent(run) else { return }
            job.trying = nil
            if !got { job.note("There is no other picture of \(job.review?.rows.first { $0.id == id }?.name ?? "that") to try.") }
        }
    }

    private func noteRefusal(_ error: Error, by host: String, called name: String) {
        guard case .provider(let status, _)? = error as? BrainError, ShopAddress.isRefusal(status) else { return }
        collectionJob.refused.insert(host)
        collectionJob.note("\(name) didn't want to be asked, so it was left alone.")
    }

    // MARK: One request

    /// A page of a site that was agreed to, following it only to another address of the same site.
    private func readPage(_ page: URL, run: Int) async throws -> ShopPage {
        var at = page
        for _ in 0...ShopAddress.mostRedirects {
            let got = try await fetchForPicture(ShopAddress.request(page: at), networkGuard: vault.pictureGuard(forPage: at), purpose: "Product page",
                                                atMost: ShopPage.mostBytes, run: run)
            guard let place = got.movedTo else {
                // What came of a longer page is read: its picture is named near the top.
                guard got.kind?.lowercased().contains("html") == true else { throw PictureLookUp.Problem.unreadable }
                let data = got.data, address = at
                return await Task.detached(priority: .userInitiated) { ShopPage(data, at: address) }.value
            }
            guard let next = ShopAddress.next(place, from: at) else { throw PictureLookUp.Problem.unreadable }
            at = next
        }
        throw PictureLookUp.Problem.unreadable
    }

    private func picture(_ lead: PictureLead, run: Int) async throws -> Data {
        var at = lead.picture
        for _ in 0...ShopAddress.mostRedirects {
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
    private func fetchForPicture(_ request: URLRequest, networkGuard: NetworkGuard, purpose: String, atMost: Int, run: Int) async throws -> GuardedHTTP.Fetched {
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
        update { $0.countPictureFetch(line, host: host, purpose: purpose, send: send, bytes: url.absoluteString.utf8.count) }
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
    private nonisolated static func smallPicture(_ data: Data) async -> Data? {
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
        if job.kind == .fix {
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
            job.stage = .added(review.doneWords)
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
