import Foundation
import InglenookCore

// Fix, Find pictures and Check prices going on while the person is away (Michael's decision, 30 Dec 2026). It is the
// longest thing Inglenook does and asks for many pages, so it needs more than an answer that is already on its way: the
// switches, the sites agreed to and the key its searches go with (`Vault.handedToCollectionJob`), and nothing else of the
// vault. It stays inside what was agreed: a site nobody has allowed is left for the person, and so is a name only an AI
// could settle. Each picture is sealed as it comes, and the review once it is done.
extension AppModel {
    /// The vault while it is open. While it is locked, only what a collection's job was handed, or nothing at all.
    var jobVault: Vault { state == .unlocked ? vault : collectionJob.given ?? .fresh }

    /// The job goes on: open, or locked and carried.
    var collectionJobGoesOn: Bool { state == .unlocked || collectionJob.away.map { awayWork.queue.contains($0.id) } ?? false }

    /// After a wait that may have had a lock in it.
    func isStillLooking(since mark: LockWatch.Mark) -> Bool { stillOpen(mark) || (collectionJob.away != nil && collectionJobGoesOn) }

    // MARK: Looking

    /// Runs a collection's looking so that it goes on if the person leaves, and keeps what came of it.
    func lookAway(_ collection: ItemCollection, run: Int, _ look: @escaping @MainActor () async -> Void) async {
        let job = collectionJob, id = collection.id
        guard job.run == run else { return }
        var only: [CollectionItem.ID]?
        switch job.kind {
        case .fix: break
        case .pictures(let these), .prices(let these): only = these.map { Array($0) }
        }
        let sources = [ConnectorID.webSearch, .productPictures].filter { vault.policy.allows(.read, on: $0) }
        let away = AwayResult(kind: .collection, name: collection.name, sources: sources, again: .collection(id, job: job.kind.name, only: only))
        // Looking again is under a new row, with all there was in it.
        dropCollectionResult()
        job.away = away
        job.name = collection.name
        let began = await awayWork.begin(away, lane: brain(for: .ask).kind.rawValue) { [weak self] in
            guard let self, self.collectionJob.away?.id == away.id else { return }
            self.collectionJob.stop()
        }
        if began { await look() } else if isCurrent(run) { endLooking() }
        var why = awayWork.end(away.id)
        guard job.run == run, job.away?.id == away.id else { return }
        if job.isPaused { why = .locked }
        guard let result = collectionResult(stop: why) else { return }
        if state == .unlocked {
            // Nothing was found and the person is there to read why: that is the whole of it.
            if case .stopped = job.stage, job.isWatched { return dropCollectionResult() }
            // It came to something that had to wait for the person, and this is where it says so.
            if job.isPaused { job.stage = .stopped(AwayStop.locked.words) }
            fileAway(result)
            await fillPictures(run: run)
        } else {
            fileAway(result)
            job.clear()
        }
    }

    /// How far it has got, for the count on the Lock Screen.
    func reportCollectionJob() {
        guard let id = collectionJob.away?.id, case .working(let step) = collectionJob.stage else { return }
        switch step {
        case .pages(let done, let all), .reading(let done, let all), .pictures(let done, let all): awayWork.report(id, done: done, of: all)
        case .range, .list, .names: break
        }
    }

    /// The job as its row, with what it has found. Nil when there is none, or it has been added.
    func collectionResult(stop: AwayStop?) -> AwayResult? {
        guard let away = collectionJob.away else { return nil }
        guard let kept = packCollectionJob() else {
            switch collectionJob.stage {
            case .working, .sites, .stopped: return away.ended(nil, stop: stop)
            case .idle, .setUp, .review, .adding, .added: return nil
            }
        }
        let rows = kept.review.rows.filter { !$0.isTaken }
        return away.ended(.collection(kept), total: rows.count, found: rows.count { $0.hasChange }, needsYou: kept.review.toChoose.count, stop: stop)
    }

    // MARK: A lock

    /// As Inglenook locks. One that goes on is handed what it needs, and its pictures, which are sealed files already, leave
    /// memory. Returns what it has so far for the vault, whether or not it goes on.
    func lockCollectionJob() -> AwayResult? {
        let job = collectionJob
        // Its sheet goes with the lock.
        job.isWatched = false
        guard let away = job.away else { return nil }
        guard awayWork.queue.contains(away.id) else { return collectionResult(stop: nil) }
        guard awayWork.carries(away.id), let given = vault.handedToCollectionJob() else {
            // Already stopped where iOS wouldn't let it go on.
            let why: AwayStop = awayWork.carries(away.id) ? .locked : .refused
            let result = collectionResult(stop: why)
            awayWork.stop(away.id, why)
            return result
        }
        let result = collectionResult(stop: .closed)
        job.given = given
        // Worked out now, so that no name or place of the family's is held to do it with.
        let isClear = vault.productWordsAreClear(), collection = vault.collections.collections.first { $0.id == job.collectionID }
        let items: [(id: CollectionItem.ID, name: String, code: ProductCode?)]
        if let rows = job.review?.rows {
            items = rows.map { ($0.id, $0.name, $0.code) }
        } else {
            items = collection?.items.map { ($0.id, $0.name, $0.code) } ?? []
        }
        job.clearNames = CollectionSearch.ClearNames(range: collection.flatMap { CollectionSearch.range(of: $0, isClear: isClear) }, items, isClear: isClear)
        job.pictures = job.pictures.mapValues { $0.held(open: false) }
        job.choicePictures = job.choicePictures.mapValues { $0.held(open: false) }
        // Nobody is here to say which sites may be asked, so it goes on with those that may already.
        job.choose(CollectionJob.SiteAnswer())
        return result
    }

    /// As Inglenook locks, once `lockCollectionJob` has settled whether it goes on: each host it may still ask, and the most
    /// it may spend. A send already on its way has its own line.
    func collectionAhead() -> (asking: [AwayAsking], spending: AwaySpending?) {
        let job = collectionJob
        // What it may cost is still being asked, so it has sent nothing and will pause.
        guard let id = job.away?.id, awayWork.queue.isWorking(id), !job.isAgreeing else { return ([], nil) }
        let goesOn = job.given != nil, searcher = brain(for: .ask), lacking = lackingRows
        let unsearched: Int
        if job.review == nil {
            unsearched = vault.collections.collections.first { $0.id == job.collectionID }?.items.count ?? 0
        } else {
            unsearched = lacking.count { !job.searched.contains($0.id) && !job.held.contains($0.id) }
        }
        let maySearch = goesOn && collectionSearchProblem == nil && (job.review == nil || unsearched > 0)
        var spending: AwaySpending?
        if maySearch || job.isSearching {
            let guess = CostEstimate.collection(things: maySearch ? unsearched : 0, upTo: vault.searchLimits.allowance(on: Date()))
            spending = AwaySpending(searcher, for: .collections, guess: guess, countsSearches: true)
        }
        guard goesOn else { return ([], spending) }
        var asking: [AwayAsking] = []
        if maySearch, let host = WebSearch.host(searcher.kind) { asking.append(AwayAsking(host: host, purpose: CollectionSearch.purpose, source: .webSearch)) }
        guard vault.productPicturesOn else { return (asking, spending) }
        var hosts: [String] = []
        if !isForPrices, job.review == nil || lacking.contains(where: { $0.before?.pictureCode != nil }) { hosts += [PictureLookUp.host, PictureLookUp.imageHost] }
        hosts += vault.pictureSites.sites.filter(\.allowed).map(\.name)
        // Many shops keep their pictures at a host of their own.
        let leads = job.leads.values.flatMap { $0 }.filter { vault.pictureSites.allows($0.page) }
        hosts += Set(leads.compactMap { $0.picture.host?.lowercased() }).sorted()
        var seen = job.refused
        for host in hosts where seen.insert(host).inserted { asking.append(AwayAsking(host: host, purpose: "Product pages and pictures", source: .productPictures)) }
        return (asking, spending)
    }

    /// After Face ID: the newest that waits is put up on its collection's page. One still looking has its pictures again.
    func openCollectionJob() async {
        let job = collectionJob
        job.given = nil
        job.clearNames = nil
        if job.away != nil { return await fillPictures(run: job.run) }
        guard !job.isBusy else { return }
        for result in vault.away.results.reversed() {
            guard case .collection(let kept)? = result.finding else { continue }
            if await showCollectionJob(kept, for: result) { return }
        }
    }

    /// The pictures found while this was locked, back from their files.
    private func fillPictures(run: Int) async {
        let job = collectionJob, mark = openMark
        guard state == .unlocked else { return }
        let bare = (Array(job.pictures.values) + Array(job.choicePictures.values)).filter(\.jpeg.isEmpty).map(\.picture)
        guard !bare.isEmpty else { return }
        let opened = await openedPictures(bare)
        guard stillOpen(mark), job.run == run else { return }
        func filled(_ one: NewPicture) -> NewPicture { opened[one.picture.id].map { NewPicture(jpeg: $0, picture: one.picture) } ?? one }
        job.pictures = job.pictures.mapValues(filled)
        job.choicePictures = job.choicePictures.mapValues(filled)
    }

    /// The small pictures in these files, by the picture's own id.
    func openedPictures(_ pictures: [ItemPicture]) async -> [ItemPicture.ID: Data] {
        guard let key = vault.pictureKey, !isUITest else { return [:] }
        return await Task.detached(priority: .userInitiated) { () -> [ItemPicture.ID: Data] in
            var opened: [ItemPicture.ID: Data] = [:]
            let store = CollectionPictureStore()
            for picture in pictures {
                if let sealed = store.load(picture.id), let jpeg = try? SealedPicture.open(sealed, id: picture.id, key: key) { opened[picture.id] = jpeg }
            }
            return opened
        }.value
    }

    // MARK: Coming back to it

    /// Puts what was found up to look through, unless another collection has something up. False when it can't be.
    func showCollectionJob(_ kept: KeptCollectionJob, for result: AwayResult) async -> Bool {
        if collectionJob.away?.id == result.id, collectionJob.isBusy { return true }
        await restoreCollectionJob(kept)
        guard collectionJob.collectionID == kept.collectionID, case .review = collectionJob.stage else { return false }
        collectionJob.away = result
        collectionJob.name = kept.name
        return true
    }

    /// Carry on: what was found stays, and only the rest is looked for.
    func carryOnCollection(_ result: AwayResult, _ id: ItemCollection.ID, job name: String, only: [CollectionItem.ID]?) async -> AwayReview? {
        let kind: CollectionJob.Kind = switch name {
        case CollectionJob.Kind.pictures(only: nil).name: .pictures(only: only.map { Set($0) })
        case CollectionJob.Kind.prices(only: nil).name: .prices(only: only.map { Set($0) })
        default: .fix
        }
        if case .collection(let kept)? = result.finding {
            guard await showCollectionJob(kept, for: result) else { return await openAwayResult(result) }
            let rest = Set(lackingRows.map(\.id))
            if rest.isEmpty { return .collection(collectionJob.kind, id) }
            // It begins again under a row of its own, which has all of this in it.
            lookAgain(for: rest)
            return .collection(collectionJob.kind, id)
        }
        update { $0.away.remove(result.id) }
        guard startCollectionJob(kind, for: id) else { return nil }
        return .collection(kind, id)
    }

    /// One an older version kept with the place, for a day: it is on Home with the rest from now on.
    func takeUpCollectionJob(_ kept: KeptCollectionJob) {
        guard collectionJob.away == nil, collectionJob.collectionID == kept.collectionID, case .review = collectionJob.stage else { return }
        collectionJob.away = AwayResult(kind: .collection, name: kept.name, again: nil)
        collectionJob.name = kept.name
        if let result = collectionResult(stop: kept.wasLooking ? .locked : nil) { fileAway(result) }
    }

    /// It was added, or none of it was wanted.
    func dropCollectionResult() {
        guard let id = collectionJob.away?.id else { return }
        collectionJob.away = nil
        update { $0.away.remove(id) }
    }
}
