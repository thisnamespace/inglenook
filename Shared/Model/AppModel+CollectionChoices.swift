import Foundation
import InglenookCore

// What the person can do while they look through what Fix or Find pictures found (Michael, 30 Dec 2026): say what
// a rough name is, leave it as it is, look again for one, allow a site, or use a photo of their own. Then what a
// lock keeps of it, so an evening's pictures aren't lost to a phone put down.
extension AppModel {
    private var isLookingThrough: Bool { if case .review = collectionJob.stage { collectionJob.trying == nil } else { false } }

    // MARK: Which one it is

    /// The person's choice for a rough name: one thing in the range, or two run together.
    func choose(_ entries: [RangeEntry], for id: CollectionItem.ID) {
        let job = collectionJob
        guard isLookingThrough, let first = entries.first else { return }
        job.pictures[id] = nil
        job.review?.choose(entries, for: id)
        job.review?.clearOutcome(for: id)
        // Its picture is here already, or is fetched now, from a site that was agreed to.
        if let ready = job.choicePictures[first.id] {
            job.pictures[id] = ready
            job.review?.setPicture(true, for: id)
            return
        }
        let entry = job.range.entry(first.id) ?? first
        if let page = entry.page { job.pages[id] = [page] }
        job.leads[id] = entry.leads.filter { vault.pictureSites.allows($0.page) }
        guard job.review?.rows.first(where: { $0.id == id })?.needsPicture == true else { return }
        let run = job.run
        job.trying = id
        Task {
            let got = await takeNextPicture(for: id, run: run)
            guard isCurrent(run) else { return }
            job.trying = nil
            if !got { job.review?.setOutcome(.noPage, for: id) }
        }
    }

    /// "Leave it as it is", which isn't asked again. Only Fix is about the names.
    func leaveName(of id: CollectionItem.ID) {
        let job = collectionJob
        guard isLookingThrough, let row = job.review?.rows.first(where: { $0.id == id }), let before = row.before else { return }
        job.pictures[id] = nil
        job.review?.leave(id)
        if row.needsPicture { job.review?.setOutcome(.noPage, for: id) }
        guard job.kind == .fix, let collection = job.collectionID else { return }
        update { vault in
            guard var changed = vault.collections.collections.first(where: { $0.id == collection }) else { return }
            changed.remember(before.name, as: id)
            vault.collections.update(changed)
        }
    }

    /// The range's things with words like these, or the first of them with nothing typed: for "Something else".
    func rangeEntries(like words: String) -> [RangeEntry] {
        let range = collectionJob.range
        return words.trimmingCharacters(in: .whitespaces).isEmpty ? Array(range.entries.sorted { $0.name < $1.name }.prefix(60)) : range.likely(words, limit: 20)
    }

    /// Asks the brain in use to pick from the list for the names plain code can't settle. It is given each rough
    /// name and the numbered things it may be, and only a number from that list is taken. Not without the consent
    /// it has already, since plain code's own suggestions stand without it.
    func askWhichIsMeant(in collection: ItemCollection, run: Int) async {
        let job = collectionJob, settings = brain(for: .ask), kind = settings.kind
        guard job.kind == .fix, !isUITest, mayFixCollections, !vault.needsCloudConsent(for: settings), (try? checkReady(settings)) != nil else { return }
        let isClear: (String) -> Bool = kind.leavesDevice ? collectionWordsAreClear : { _ in true }
        let questions = (job.review?.toChoose ?? []).compactMap { row -> RangePick.Question? in
            guard let said = row.before?.name, isClear(said) else { return nil }
            let options = job.range.likely(said).filter { isClear($0.name) }
            return options.isEmpty ? nil : RangePick.Question(id: row.id, said: said, options: options)
        }
        guard !questions.isEmpty else { return }
        let range = CollectionSearch.range(of: collection, isClear: isClear)
        let system = RangePick.system, user = RangePick.prompt(questions, range: range), purpose = "Matching names in a collection"
        // An extra nobody asked for by name, so it never goes past a spending limit and never asks to.
        guard costStop(CostJob(settings, guess: CostEstimate.short(characters: user.count))) == nil else { return }
        do {
            let reply: String
            switch kind {
            case .onDevice:
                reply = try await OnDeviceBrain.respond(system: system, user: user)
            case .privateCloud:
                reply = try await logged(EgressRecord(host: BrainKind.privateCloudDestination, purpose: purpose, sources: [.profiles],
                                                      bytesSent: (system + user).utf8.count)) {
                    try await PrivateCloudBrain.respond(system: system, user: user)
                }
            case .claude, .openAI, .gemini, .ollama:
                let request = try BrainRequest.make(settings: settings, apiKey: vault.brainKey(for: kind), system: system, user: user)
                let networkGuard = vault.networkGuard(sendingTo: settings)
                let sent = try await logged(EgressRecord(host: request.url?.host ?? "", purpose: purpose, sources: [.profiles],
                                                         bytesSent: request.httpBody?.count ?? 0)) {
                    try await counted(request, networkGuard: networkGuard, for: .collections)
                }
                reply = try BrainRequest.text(from: sent.data, kind: kind)
            }
            guard isCurrent(run) else { return }
            job.review?.pick(RangePick.read(reply, questions), from: job.range)
        } catch {
            // Plain code's suggestions are there to choose from all the same.
            return
        }
    }

    // MARK: Another go

    /// Looks again for these, or for everything still without, once the sites named are agreed to. What was
    /// chosen and ticked meanwhile stays.
    func lookAgain(for ids: Set<CollectionItem.ID>, allowing sites: [String] = []) {
        let job = collectionJob
        guard isLookingThrough, !ids.isEmpty, let collection = vault.collections.collections.first(where: { $0.id == job.collectionID }) else { return }
        if sites.isEmpty {
            // A fresh search, by the name it has now, and sites that didn't answer may this time.
            job.searched.subtract(ids)
            job.refused = []
            for id in ids {
                job.read.subtract(job.pages[id] ?? [])
                job.pages[id] = nil
            }
            job.searchProblem = nil
        } else {
            update { vault in sites.forEach { vault.pictureSites.set($0, allowed: true) } }
        }
        job.notes = []
        job.webSearchNeed = nil
        ids.forEach { job.review?.clearOutcome(for: $0) }
        job.again = ids
        let run = job.run
        job.stage = .working(.pages(0, of: ids.count))
        job.work = Task {
            await self.findForJob(collection, run: run)
            guard self.isCurrent(run) else { return }
            self.endLooking()
        }
    }

    /// The next picture of one thing, from the review. The one it has stays until another comes.
    func tryAnotherPicture(for id: CollectionItem.ID) {
        let job = collectionJob
        guard isLookingThrough else { return }
        let run = job.run
        job.trying = id
        Task {
            let got = await takeNextPicture(for: id, run: run)
            guard isCurrent(run) else { return }
            job.trying = nil
            if !got { job.note("There is no other picture of \(job.review?.rows.first { $0.id == id }?.name ?? "that") to try.") }
        }
    }

    /// A photo of their own, for a thing nothing was found for. It waits for the same tap as the rest.
    func useOwnPhoto(_ photo: Data, for id: CollectionItem.ID) async {
        guard isLookingThrough else { return }
        let run = collectionJob.run
        let small = await Task.detached(priority: .userInitiated) { PictureSizing.jpeg(from: photo, longestSide: SealedPicture.longestSide) }.value
        guard isCurrent(run) else { return }
        guard let small else { return collectionJob.note("Inglenook couldn't read that picture. Try another one.") }
        await hold(NewPicture(jpeg: small, picture: ItemPicture(from: .yourPhoto, added: Date())), for: id)
    }

    /// "Don't add any of it": the files of what was found go too.
    func discardCollectionJob() {
        let job = collectionJob, kept = vault.collections.pictureIDs
        let waiting = (Array(job.pictures.values) + Array(job.choicePictures.values)).map(\.picture.id).filter { !kept.contains($0) }
        job.clear()
        guard !isUITest else { return }
        let store = CollectionPictureStore()
        waiting.forEach(store.delete)
    }

    // MARK: Across a lock

    /// What was found and not looked through yet, for the vault, as Inglenook locks. The pictures are sealed files already.
    func packCollectionJob() -> KeptCollectionJob? {
        let job = collectionJob
        guard let id = job.collectionID, let review = job.review, review.rows.contains(where: { $0.hasChange || $0.needsChoice }),
              let name = vault.collections.collections.first(where: { $0.id == id })?.name else { return nil }
        let wasLooking: Bool
        switch job.stage {
        case .working, .sites: wasLooking = true
        case .review: wasLooking = false
        // Being added is not lost: its own files are saved, and what the vault has is what it had.
        case .adding: wasLooking = false
        case .idle, .setUp, .added, .stopped: return nil
        }
        return KeptCollectionJob(collectionID: id, name: name, review: review, pictures: job.pictures.mapValues(\.picture),
                                 choices: job.choicePictures.mapValues(\.picture), wasLooking: wasLooking)
    }

    /// Puts it back after Face ID, to look through on the collection's own page. False when the collection has gone.
    func restoreCollectionJob(_ kept: KeptCollectionJob) async {
        let job = collectionJob, mark = openMark
        guard !job.isBusy, let key = vault.pictureKey ?? (kept.pictures.isEmpty ? Data() : nil),
              vault.collections.collections.contains(where: { $0.id == kept.collectionID }) else { return }
        let wanted = kept.pictures.map { ($0.key, $0.value) } + kept.choices.map { ($0.key, $0.value) }
        let opened = await Task.detached(priority: .userInitiated) { () -> [UUID: Data] in
            var opened: [UUID: Data] = [:]
            let store = CollectionPictureStore()
            for (id, picture) in wanted {
                if let sealed = store.load(picture.id), let jpeg = try? SealedPicture.open(sealed, id: picture.id, key: key) { opened[id] = jpeg }
            }
            return opened
        }.value
        guard stillOpen(mark), !job.isBusy else { return }
        let kind: CollectionJob.Kind = switch kept.review.source {
        case .none: .pictures(only: nil)
        case .prices: .prices(only: nil)
        case .web, .memory: .fix
        }
        job.begin(kind, kept.collectionID)
        job.review = kept.reopened(with: Set(opened.keys))
        for (id, picture) in kept.pictures { if let jpeg = opened[id] { job.pictures[id] = NewPicture(jpeg: jpeg, picture: picture) } }
        for (id, picture) in kept.choices { if let jpeg = opened[id] { job.choicePictures[id] = NewPicture(jpeg: jpeg, picture: picture) } }
        job.range = RangeList(range: kept.name, entries: kept.review.rows.flatMap { $0.suggestions + $0.pair })
        if kept.wasLooking { job.note("Inglenook locked before it had finished, so this is what it had found. Look again for the rest.") }
        job.stage = .review
    }
}
