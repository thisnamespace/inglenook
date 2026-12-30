import Foundation
import InglenookCore

// The looking in Fix, Find pictures and Check prices (Michael, 30 Dec 2026). In this order, since the first can fill
// in most of a set and the last takes a page for each: barcodes; the pages that list the whole range; rough names
// set against that list; a web search for what is still without a page, by its right name and number; one sheet for
// the sites; the lists there; then each thing's own page. Anything still without says why.
extension AppModel {
    /// The things still without what is looked for. One waiting for the person to say what it is can't be looked for.
    var lackingRows: [CollectionReview.Row] {
        let job = collectionJob
        return job.review?.rows.filter { row in
            guard !row.isTaken, !row.needsChoice, job.again?.contains(row.id) != false else { return false }
            return isForPrices ? row.price == nil : row.needsPicture && !row.hasFoundPicture
        } ?? []
    }

    /// Those with nothing to try yet either.
    private var unledRows: [CollectionReview.Row] {
        lackingRows.filter { isForPrices || collectionJob.leads[$0.id]?.isEmpty != false }
    }

    var isForPrices: Bool { if case .prices = collectionJob.kind { true } else { false } }

    func findForJob(_ collection: ItemCollection, run: Int) async {
        let job = collectionJob
        guard jobVault.productPicturesOn else {
            // Names can still be sorted out with no page asked for.
            sortOutNames(of: collection)
            await askWhichIsMeant(in: collection, run: run)
            return
        }
        func goOn() -> Bool { isCurrent(run) && !Task.isCancelled }
        if !isForPrices { await lookUpBarcodes(run: run) }
        if goOn() { await readLists(collection, run: run) }
        if goOn() {
            sortOutNames(of: collection)
            await findPages(collection, run: run)
        }
        if goOn() { await askAboutSites(run: run) }
        if goOn() { await readLists(collection, run: run) }
        if goOn() {
            sortOutNames(of: collection)
            await askWhichIsMeant(in: collection, run: run)
        }
        if goOn() {
            if job.kind == .fix { job.review?.addRest(of: job.range, listedAt: job.rangeSite) }
            useRange()
            await readPages(collection, run: run)
        }
        if goOn(), !isForPrices { await takePictures(run: run) }
        // Where the list's own picture couldn't be had, the thing's page may have another.
        if goOn(), !isForPrices, !lackingRows.isEmpty {
            await readPages(collection, run: run)
            if goOn() { await takePictures(run: run) }
        }
        if goOn(), !isForPrices { await takeChoicePictures(run: run) }
        guard isCurrent(run) else { return }
        sayWhyNot()
    }

    // MARK: Barcodes

    /// By barcode first: it is surest, and says nothing but the barcode.
    private func lookUpBarcodes(run: Int) async {
        let job = collectionJob, wanting = lackingRows
        let coded = wanting.compactMap { row in row.before?.pictureCode.map { (id: row.id, code: $0) } }.prefix(PictureLookUp.mostInARun)
        for (place, one) in coded.enumerated() {
            job.stage = .working(.pictures(place, of: wanting.count))
            guard let request = PictureLookUp.request(for: one.code), !job.refused.contains(PictureLookUp.host) else { continue }
            do {
                let wait = PictureLookUp.wait(after: job.lookedUp)
                if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
                guard isCurrent(run) else { return }
                job.lookedUp = Array(job.lookedUp.suffix(PictureLookUp.perMinute)) + [Date()]
                let reply = try await fetchForPicture(request, networkGuard: jobVault.networkGuard, purpose: "Picture look-up", atMost: 1_000_000, run: run)
                guard let url = try PictureLookUp.picture(from: reply.data, for: one.code) else { continue }
                let got = try await fetchForPicture(ShopAddress.request(picture: url), networkGuard: jobVault.networkGuard, purpose: "Picture download",
                                                    atMost: ShopPicture.mostBytes, run: run)
                guard let small = await Self.smallPicture(got.data), isCurrent(run) else { continue }
                await hold(NewPicture(jpeg: small, picture: ItemPicture(from: .openProductsFacts, added: Date(), barcode: one.code.value)), for: one.id)
            } catch {
                guard isCurrent(run), !Task.isCancelled else { return }
                noteRefusal(error, by: PictureLookUp.host, called: PictureLookUp.name)
            }
        }
    }

    // MARK: The range's own list

    /// Reads the pages that list the range, at sites agreed to, and the pages after them. Each has a dozen things
    /// or more on it, with their pictures and prices.
    private func readLists(_ collection: ItemCollection, run: Int) async {
        let job = collectionJob
        var pages = 0
        while pages < CollectionSearch.mostLists,
              let list = job.lists.first(where: { !job.read.contains($0) && jobVault.pictureSites.allows($0) && !job.refused.contains(ShopAddress.site(of: $0)) }) {
            job.read.insert(list)
            pages += 1
            job.stage = .working(.list(job.range.entries.count))
            do {
                let page = try await readPage(list, run: run)
                guard isCurrent(run) else { return }
                for entry in page.entries(seen: Date()) { job.range.add(entry) }
                job.lists += page.more.filter { !job.lists.contains($0) }
            } catch {
                guard isCurrent(run), !Task.isCancelled else { return }
                if let moved = error as? MovedElsewhere, !job.lists.contains(moved.to) { job.lists.append(moved.to) }
                noteRefusal(error, by: ShopAddress.site(of: list), called: ShopAddress.site(of: list))
            }
            // Fix wants the whole range. The others are done as soon as nothing is missing.
            guard job.kind != .fix else { continue }
            useRange()
            if unledRows.isEmpty { return }
        }
        useRange()
    }

    private func sortOutNames(of collection: ItemCollection) {
        collectionJob.review?.sortOut(with: collectionJob.range, of: collection)
        useRange()
    }

    /// What a row is in the range: what was chosen or matched for it, or the one with its very name or number.
    private func rangeEntry(for row: CollectionReview.Row) -> RangeEntry? {
        let range = collectionJob.range
        switch row.choice {
        case .one(let entry), .both(let entry, _): return range.entry(entry.id) ?? range.same(as: entry.name, code: entry.number) ?? entry
        case .open, .leftAsItIs: return range.same(as: row.name, code: row.code)
        }
    }

    /// Gives each thing what the range's list has for it: its price, its picture to try and its own page.
    private func useRange() {
        let job = collectionJob
        for row in job.review?.rows ?? [] where !row.isTaken && !row.needsChoice {
            guard let entry = rangeEntry(for: row) else { continue }
            if let price = entry.price { job.review?.setPrice(price, for: row.id) }
            if let page = entry.page, job.pages[row.id]?.contains(page) != true { job.pages[row.id, default: []].insert(page, at: 0) }
            let had = job.leads[row.id] ?? []
            if row.needsPicture, !row.hasFoundPicture, had.isEmpty { job.leads[row.id] = entry.leads }
        }
    }

    // MARK: A page for each

    /// The page of each thing the lists had nothing for, a few to a search, by its right name and its number.
    private func findPages(_ collection: ItemCollection, run: Int) async {
        let job = collectionJob
        // Where its price was last seen is the first place to look for it.
        for row in lackingRows where job.pages[row.id]?.isEmpty != false {
            if let page = row.before?.lastPrice?.address { job.pages[row.id] = [page] }
        }
        // Only what has no page to try, or none that may be asked, is searched for.
        let needing = unledRows.filter { row in
            !job.searched.contains(row.id) && job.pages[row.id]?.contains { !job.refused.contains(ShopAddress.site(of: $0)) } != true
        }
        guard !needing.isEmpty else { return }
        if let problem = collectionSearchProblem {
            job.webSearchNeed = problem
            job.searchProblem = "Web search was off, so no page was looked for."
            return
        }
        let (asked, held, later) = askableNames(needing.map { ($0.id, $0.name, $0.code) })
        job.held.formUnion(held)
        if !later.isEmpty { job.searchProblem = "It was found while Inglenook was locked. Look again to look it up." }
        let range = rangeToLookUp(of: collection)
        for start in stride(from: 0, to: asked.count, by: CollectionSearch.pageBatch) {
            job.stage = .working(.pages(start, of: asked.count))
            // Today's searches ran out part-way: the rest go on with what there is.
            if let problem = collectionSearchProblem {
                job.note("\(problem) \(asked.count - start) \(asked.count - start == 1 ? "thing wasn't" : "things weren't") looked up.")
                job.searchProblem = "Today's web searches ran out before this one."
                return
            }
            let batch = Array(asked[start..<min(start + CollectionSearch.pageBatch, asked.count)])
            do {
                let reply = try await searchForCollection(CollectionSearch.pageWords(range, batch), instructions: CollectionSearch.pageInstructions,
                                                          maxTokens: CollectionSearch.pageTokens)
                guard isCurrent(run) else { return }
                job.searched.formUnion(batch.map(\.id))
                job.lists += CollectionSearch.lists(from: reply).filter { !job.lists.contains($0) }
                for (id, pages) in CollectionSearch.pages(from: reply, asked: batch, range: range) {
                    let had = job.pages[id] ?? []
                    job.pages[id] = pages + had.filter { !pages.contains($0) }
                }
            } catch {
                guard isCurrent(run), !Task.isCancelled else { return }
                let words = searchWords(for: error)
                job.note(words)
                job.searchProblem = words
                // A key it refused is refused the next time too.
                if case .provider(let status, _)? = error as? BrainError, status == 401 || status == 403 { return }
            }
        }
    }

    /// One sheet for all the sites not agreed to yet, the best of them ticked. Nothing goes to one before the tap on it.
    private func askAboutSites(run: Int) async {
        let job = collectionJob, lacking = unledRows, wanted = Set(lacking.map(\.id))
        // A rough name still open needs the range's list as much as a picture does.
        let wanting = lacking.count + (job.kind == .fix ? job.review?.toChoose.count ?? 0 : 0)
        let offers = jobVault.pictureSites.offers(for: job.pages.filter { wanted.contains($0.key) }, lists: job.lists, wanting: wanting, refusing: job.refused)
        // Locked, there is nobody to ask: those agreed to are enough for now, and the rest say so in the review.
        guard !offers.isEmpty, state == .unlocked else { return }
        let chosen: CollectionJob.SiteAnswer = await withCheckedContinuation { answer in
            job.answer = answer
            job.stage = .sites(offers)
        }
        // Stopped, or gone on without, is no answer, so they are asked about again next time.
        guard isCurrent(run), !Task.isCancelled, !chosen.allowed.isEmpty, state == .unlocked else { return }
        update { vault in
            for site in chosen.allowed { vault.pictureSites.set(site, allowed: true) }
            // One unticked by hand is a no. One that was never ticked hasn't been answered.
            for site in chosen.declined { vault.pictureSites.set(site, allowed: false) }
        }
    }

    /// Reads each agreed page once, one after another, for the picture, the number and the price it gives.
    private func readPages(_ collection: ItemCollection, run: Int) async {
        let job = collectionJob, order = unledRows.map(\.id)
        let stops = jobVault.pictureSites.stops(for: job.pages.filter { order.contains($0.key) }, in: order)
        var found: [CollectionItem.ID: [PictureLead]] = [:]
        func isDone(_ id: CollectionItem.ID) -> Bool {
            isForPrices ? job.review?.rows.first { $0.id == id }?.price != nil : found[id]?.isEmpty == false
        }
        for (place, stop) in stops.enumerated() {
            job.stage = .working(.reading(place, of: stops.count))
            // One of a thing's pages is enough, one read as a list has been read, and a site that said no isn't asked again.
            guard !job.refused.contains(stop.site), !job.read.contains(stop.page), !stop.things.allSatisfy(isDone) else { continue }
            job.read.insert(stop.page)
            do {
                let page = try await readPage(stop.page, run: run)
                guard isCurrent(run) else { return }
                for id in stop.things {
                    guard let row = job.review?.rows.first(where: { $0.id == id }) else { continue }
                    // Matched by its own number and never by one the search has only just given: where the page
                    // says another, that one goes.
                    guard let match = page.match(nameToMatch(row), code: row.before?.code, barcode: row.before?.barcode, range: job.range.title,
                                                 alone: stop.things.count == 1) else {
                        job.review?.setOutcome(.notAboutIt(stop.site), for: id)
                        // It may still be what a rough name meant: one more to choose from, and never taken by itself.
                        if stop.things.count == 1, !isForPrices, let about = page.about(seen: Date()) { job.review?.suggest(about, for: id) }
                        continue
                    }
                    found[id, default: []] += match.pictures.map { PictureLead(picture: $0, page: stop.page) }
                    if job.kind == .fix, let number = match.number { job.review?.setNumber(number, for: id) }
                    if let pence = match.pence {
                        job.review?.setPrice(ShopPrice(pence: pence, site: stop.site, seen: Date(), page: stop.page), for: id)
                    } else if isForPrices {
                        job.review?.setOutcome(.noPrice(stop.site), for: id)
                    }
                    if match.pictures.isEmpty, !isForPrices { job.review?.setOutcome(.noPicture(stop.site), for: id) }
                }
            } catch {
                guard isCurrent(run), !Task.isCancelled else { return }
                let why = outcome(of: error, at: stop.site)
                for id in stop.things {
                    job.review?.setOutcome(why, for: id)
                    if let moved = error as? MovedElsewhere { job.pages[id, default: []].append(moved.to) }
                }
                noteRefusal(error, by: stop.site, called: stop.site)
            }
        }
        for (id, leads) in PictureLead.withoutShared(found) {
            if leads.isEmpty, found[id]?.isEmpty == false, let page = found[id]?.first?.page {
                // The same one for several things is a shop's own mark.
                job.review?.setOutcome(.noPicture(ShopAddress.site(of: page)), for: id)
            }
            job.leads[id] = leads
        }
    }

    /// Its right name where one was matched, though Find pictures leaves the rough one on the list.
    private func nameToMatch(_ row: CollectionReview.Row) -> String {
        switch row.choice {
        case .one(let entry), .both(let entry, _): entry.name
        case .open, .leftAsItIs: row.name
        }
    }

    private func outcome(of error: Error, at site: String) -> PictureOutcome {
        if let moved = error as? MovedElsewhere { return .moved(from: site, to: ShopAddress.site(of: moved.to)) }
        if case .provider(let status, _)? = error as? BrainError, ShopAddress.isRefusal(status) { return .refused(site) }
        return .noAnswer(site)
    }

    // MARK: The pictures

    /// The first picture of each that can be had, in the order they are listed.
    private func takePictures(run: Int) async {
        let job = collectionJob, bare = lackingRows
        let had = job.review?.picturesFound ?? 0
        var got = had
        for row in bare {
            job.stage = .working(.pictures(got, of: had + bare.count))
            if await takeNextPicture(for: row.id, run: run) { got += 1 }
            guard isCurrent(run), !Task.isCancelled else { return }
        }
    }

    /// Goes down a thing's list until one is a picture. False when none is.
    func takeNextPicture(for id: CollectionItem.ID, run: Int) async -> Bool {
        let job = collectionJob
        while isCurrent(run), let lead = job.leads[id]?.first {
            job.leads[id]?.removeFirst()
            guard let new = await picture(from: lead, run: run, failed: { job.review?.setOutcome($0, for: id) }) else {
                guard isCurrent(run), !Task.isCancelled else { return false }
                continue
            }
            await hold(new, for: id)
            return isCurrent(run)
        }
        return false
    }

    private func picture(from lead: PictureLead, run: Int, failed: (PictureOutcome) -> Void) async -> NewPicture? {
        let job = collectionJob, host = lead.picture.host?.lowercased() ?? "", site = ShopAddress.site(of: lead.page)
        guard !job.refused.contains(host) else {
            failed(.refused(host))
            return nil
        }
        do {
            let data = try await picture(lead, run: run)
            guard let small = await Self.smallPicture(data) else {
                failed(.unreadable(site))
                return nil
            }
            guard isCurrent(run) else { return nil }
            return NewPicture(jpeg: small, picture: ItemPicture(from: .productPage, added: Date(), site: site))
        } catch {
            guard isCurrent(run), !Task.isCancelled else { return nil }
            failed(outcome(of: error, at: host))
            noteRefusal(error, by: host, called: host)
            return nil
        }
    }

    /// A picture of each thing there is to choose from, so the choice can be made by eye. One that a list gave no
    /// picture for has its own page read, up to a couple of dozen of them.
    private func takeChoicePictures(run: Int) async {
        let job = collectionJob
        var seen = Set<RangeEntry.ID>(), pages = 0
        let offered = (job.review?.toChoose ?? []).flatMap { $0.suggestions + $0.pair }.filter { seen.insert($0.id).inserted && job.choicePictures[$0.id] == nil }
        for (place, one) in offered.prefix(60).enumerated() {
            job.stage = .working(.pictures(place, of: offered.count))
            var entry = job.range.entry(one.id) ?? one
            if entry.pictures.isEmpty, pages < 24, let address = entry.page, jobVault.pictureSites.allows(address), !job.read.contains(address),
               !job.refused.contains(ShopAddress.site(of: address)) {
                pages += 1
                job.read.insert(address)
                if let page = try? await readPage(address, run: run), let match = page.match(entry.name, code: entry.number, range: job.range.title, alone: true) {
                    entry.pictures = match.pictures
                    entry.list = address
                }
                guard isCurrent(run), !Task.isCancelled else { return }
            }
            for lead in entry.leads.prefix(2) where jobVault.pictureSites.allows(lead.page) {
                let new = await picture(from: lead, run: run, failed: { _ in })
                guard isCurrent(run), !Task.isCancelled else { return }
                guard let new else { continue }
                await saveWaiting(new)
                guard isCurrent(run) else { return }
                job.choicePictures[entry.id] = new.held(open: state == .unlocked)
                break
            }
        }
    }

    /// Puts a found picture on its thing in the review, and its sealed file on this device, so a lock can't lose it.
    func hold(_ new: NewPicture, for id: CollectionItem.ID) async {
        let run = collectionJob.run
        await saveWaiting(new)
        guard isCurrent(run) else { return }
        collectionJob.pictures[id] = new.held(open: state == .unlocked)
        collectionJob.review?.setPicture(true, for: id)
    }

    // MARK: Why not

    /// The sites that have a page for a thing and haven't been agreed to.
    func sitesToAllow(for id: CollectionItem.ID) -> [String] {
        let job = collectionJob
        let pages = job.pages[id] ?? []
        let from = pages.isEmpty ? job.lists : pages
        var sites: [String] = []
        for page in from where !jobVault.pictureSites.allows(page) {
            let site = ShopAddress.site(of: page)
            if !sites.contains(site) { sites.append(site) }
        }
        return Array(sites.prefix(3))
    }

    /// Gives each thing still without a picture its reason.
    private func sayWhyNot() {
        let job = collectionJob
        for row in lackingRows {
            if job.held.contains(row.id) {
                job.review?.setOutcome(.held, for: row.id)
                continue
            }
            let sites = sitesToAllow(for: row.id), pages = job.pages[row.id] ?? []
            if !sites.isEmpty, !pages.contains(where: jobVault.pictureSites.allows) {
                job.review?.setOutcome(.notAllowed(sites), for: row.id)
            } else if Task.isCancelled {
                job.review?.setOutcome(.stopped, for: row.id)
            } else if let problem = job.searchProblem, !job.searched.contains(row.id) {
                job.review?.setOutcome(.notSearched(problem), for: row.id)
            } else {
                job.review?.setOutcome(.noPage, for: row.id)
            }
        }
    }

    func noteRefusal(_ error: Error, by host: String, called name: String) {
        guard case .provider(let status, _)? = error as? BrainError, ShopAddress.isRefusal(status) else { return }
        collectionJob.refused.insert(host)
        collectionJob.note("\(name) wouldn't answer Inglenook, so it was left alone.")
    }
}
