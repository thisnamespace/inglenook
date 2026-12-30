import InglenookCore
import SwiftUI

// Fix and Find pictures on a collection (Michael, 30 Dec 2026): how far it has got, the sites it may ask, and
// one screen at the end with a picture, a name and a number for each, to look through and add with one tap. The
// work is `AppModel.collectionJob`, which carries on while this is closed.

struct CollectionJobSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let kind: CollectionJob.Kind
    let collectionID: ItemCollection.ID
    /// The sites ticked on the sheet that asks about them.
    @State private var ticked: Set<String> = []

    private var job: CollectionJob { model.collectionJob }
    private var isHere: Bool { job.collectionID == collectionID }
    private var title: String {
        switch isHere && job.isBusy ? job.kind : kind {
        case .fix: return "Fix"
        case .pictures: return "Find pictures"
        case .prices: return "Check prices"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if isHere { stage } else if job.isBusy { elsewhere }
                }
                .collectionPage()
            }
            .background(Brand.page.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // At the largest text the button is in the page, not over it.
                if isHere, !typeSize.isAccessibilitySize, hasFoot { CollectionFootBar { foot } }
            }
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { CloseToolbarItem() }
        }
        // Once, as it opens: the tap that opened it was the ask.
        .onAppear {
            job.isWatched = true
            model.startCollectionJob(kind, for: collectionID)
        }
        .onDisappear { job.isWatched = false }
        .cloudConsentSheet(for: .inPlace, model: model, when: isHere && job.isWorking)
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 520)
        #endif
    }

    @ViewBuilder private var stage: some View {
        switch job.stage {
        case .idle: EmptyView()
        case .setUp: CollectionJobSetUp(kind: job.kind) { withoutPictures in
            model.startCollectionJob(job.kind, for: collectionID, withoutPictures: withoutPictures)
        }
        case .working(let step): working(step)
        case .sites(let offers): sites(offers)
        case .review, .adding: CollectionReviewView(job: job, foot: typeSize.isAccessibilitySize ? AnyView(foot) : nil)
        case .added(let words): added(words)
        case .stopped(let words): stopped(words)
        }
    }

    /// The sites that come up ticked: the fewest with a page for everything.
    private var best: Set<String> {
        guard case .sites(let offers) = job.stage else { return [] }
        return Set(offers.filter(\.isBest).map(\.site))
    }

    /// The button along the foot, for the two stages that have one.
    private var hasFoot: Bool {
        switch job.stage {
        case .sites, .review, .adding: true
        default: false
        }
    }

    @ViewBuilder private var foot: some View {
        if case .sites = job.stage {
            Button(ticked.isEmpty ? "Go on without them" : ticked.count == 1 ? "Allow \(ticked.first ?? "this site")" : "Allow these \(ticked.count) sites") {
                // One unticked here is a no. One left as it was isn't an answer.
                job.choose(CollectionJob.SiteAnswer(allowed: ticked, declined: ticked.isEmpty ? [] : best.subtracting(ticked)))
            }
                .buttonStyle(CollectionFootButtonStyle(prominent: true))
                .accessibilityIdentifier("picture-sites-use")
        } else if job.stage == .review, job.review?.rows.contains(where: \.hasChange) != true, job.review?.toChoose.isEmpty != false {
            // Nothing to add: only why.
            Button("Done") {
                model.discardCollectionJob()
                dismiss()
            }
            .buttonStyle(CollectionFootButtonStyle(prominent: true))
            .accessibilityIdentifier("collection-job-done")
        } else {
            let adding = job.stage == .adding
            Button(adding ? "Adding" : job.review?.confirmWords ?? "Nothing is ticked") { Task { await model.addCollectionJob() } }
                .buttonStyle(CollectionFootButtonStyle(prominent: true))
                .disabled(adding || job.review?.confirmWords == nil || job.trying != nil)
                .accessibilityIdentifier("collection-job-add")
        }
    }

    private var elsewhere: some View {
        let other = model.vault.collections.collections.first { $0.id == job.collectionID }?.name ?? "another collection"
        return VStack(alignment: .leading, spacing: 12) {
            Text("Inglenook is still on \(other). \(job.status.words)").foregroundStyle(Color.primary)
            Text("Open that collection to look through it, or leave it and start here.").foregroundStyle(Brand.inkMuted)
            Button("Leave it and start here") {
                model.discardCollectionJob()
                model.startCollectionJob(kind, for: collectionID)
            }
            .buttonStyle(CollectionFootButtonStyle(prominent: false))
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func working(_ step: CollectionStep) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            // A bar once there is something to count, and a spinner before.
            if let progress = step.progress {
                ProgressView(value: progress) { Text(job.isStopping ? "Stopping" : step.words).foregroundStyle(Color.primary) }
            } else {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(job.isStopping ? "Stopping" : step.words).foregroundStyle(Color.primary)
                }
                .accessibilityElement(children: .combine)
            }
            Text("You can close this, or leave Inglenook. It carries on, and Home says when it is done.").font(.subheadline).foregroundStyle(Brand.inkMuted)
            Button("Stop and see what it has") { job.stop() }
                .buttonStyle(CollectionFootButtonStyle(prominent: false))
                .disabled(job.isStopping)
                .accessibilityIdentifier("collection-job-stop")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: The sites

    private func sites(_ offers: [PictureSites.Offer]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Which sites may Inglenook ask?").font(.headline).foregroundStyle(Color.primary).accessibilityAddTraits(.isHeader)
                Text("The search found pages there. The ones ticked have everything between them, and none is asked before you tap Allow. Each is asked only for its pages of products and their pictures, which may be kept on a host of the site's own. Nothing about you or your family goes. As with any website, it sees this device's internet address.")
                    .font(.subheadline).foregroundStyle(Brand.inkMuted)
            }
            VStack(spacing: 0) {
                ForEach(offers) { offer in
                    Toggle(isOn: Binding(get: { ticked.contains(offer.site) }, set: { on in if on { ticked.insert(offer.site) } else { ticked.remove(offer.site) } })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(offer.site).foregroundStyle(Color.primary)
                            Text(offer.words).font(.subheadline).foregroundStyle(Brand.inkMuted)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .accessibilityIdentifier("picture-site-\(offer.site)")
                    if offer != offers.last { Divider().padding(.leading, 14) }
                }
            }
            .background(Surface.card, in: .rect(cornerRadius: 16))
            if offers.count > 1, ticked.count < offers.count {
                Button("Tick all of them") { ticked = Set(offers.map(\.site)) }
                    .frame(minHeight: 44)
            }
            Text("Once a site is allowed you aren't asked about it again. Change your mind in Settings, Connections, Product pictures.")
                .font(.footnote).foregroundStyle(Brand.inkMuted)
            if typeSize.isAccessibilitySize { foot }
        }
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { ticked = best }
    }

    // MARK: The end

    private func added(_ words: String) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            NoticeRow(words, kind: .done).accessibilityIdentifier("collection-job-added")
            Button("Done") {
                job.clear()
                dismiss()
            }
            .buttonStyle(CollectionFootButtonStyle(prominent: true))
            .accessibilityIdentifier("collection-job-done")
            if model.canUndoCollectionJob {
                Button("Undo", systemImage: "arrow.uturn.backward") { model.undoCollectionJob() }
                    .buttonStyle(CollectionFootButtonStyle(prominent: false))
                    .accessibilityHint("Puts the collection back as it was before all of this")
                    .accessibilityIdentifier("collection-job-undo")
            }
        }
    }

    private func stopped(_ words: String) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            NoticeRow(words).accessibilityIdentifier("collection-job-stopped")
            ForEach(job.notes.filter { $0 != words }, id: \.self) { NoticeRow($0) }
            if job.webSearchNeed != nil { WebSearchNeedRow(words: job.webSearchNeed == words ? nil : job.webSearchNeed) }
            Button("Try again", systemImage: "arrow.clockwise") { model.startCollectionJob(job.kind, for: collectionID) }
                .buttonStyle(CollectionFootButtonStyle(prominent: false))
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The web couldn't be searched: why, and the way to switch it on.
private struct WebSearchNeedRow: View {
    let words: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let words { Text(words).foregroundStyle(Color.primary) }
            Text("With Web search on, Inglenook can look things up and find the pages their pictures are on.")
                .font(.subheadline).foregroundStyle(Brand.inkMuted)
            NavigationLink("Open Web search") { WebSearchSettingsView() }
                .buttonStyle(CollectionFootButtonStyle(prominent: false))
                .accessibilityIdentifier("collection-job-web-search")
        }
        .fixedSize(horizontal: false, vertical: true)
        .homeCard(padding: 14)
    }
}

/// What has to be on first, each with its button here. Asked once: after that the tap on Fix or Find pictures
/// is the only one there is.
private struct CollectionJobSetUp: View {
    @Environment(AppModel.self) private var model
    let kind: CollectionJob.Kind
    /// Starts it, with pictures left out or not.
    let start: (Bool) -> Void

    private var title: String {
        switch kind {
        case .fix: "Find pictures and prices as well?"
        case .pictures: "Find a picture of each thing?"
        case .prices: "Look up what shops ask?"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if kind == .fix, !model.mayFixCollections {
                Text(model.brainAvailable(for: .ask) ? "Choose Read and write for Profiles, and AI can correct the names and add the rest of the range, for you to check first."
                                                    : "Fix needs an AI to ask. Choose one in Settings, Brain.")
                    .foregroundStyle(Color.primary)
                if model.brainAvailable(for: .ask) {
                    NavigationLink("Let AI fix this") { ConnectorView(manifest: ConnectorManifest.manifest(for: .profiles)) }
                        .buttonStyle(CollectionFootButtonStyle(prominent: true))
                } else {
                    NavigationLink("Choose a brain") { BrainSettingsView() }
                        .buttonStyle(CollectionFootButtonStyle(prominent: true))
                }
                Button("I've done that") { start(false) }.buttonStyle(CollectionFootButtonStyle(prominent: false))
            } else if !model.vault.productPicturesOn {
                Text(title)
                    .font(.headline).foregroundStyle(Color.primary).accessibilityAddTraits(.isHeader)
                ProductPictureFacts()
                Button("Switch on Product pictures") {
                    Task {
                        await model.setGrant(Grant(access: .read), for: .productPictures)
                        start(false)
                    }
                }
                .buttonStyle(CollectionFootButtonStyle(prominent: true))
                .accessibilityIdentifier("product-pictures-on")
                if kind == .fix {
                    Button("Fix the names without pictures") { start(true) }
                        .buttonStyle(CollectionFootButtonStyle(prominent: false))
                }
            } else {
                // Switched on in Settings meanwhile.
                Button("Start") { start(false) }.buttonStyle(CollectionFootButtonStyle(prominent: true))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// What finding a picture sends, and to whom, in the words the switch and Settings both use.
struct ProductPictureFacts: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let searcher = WebSearch.searcher(model.brain(for: .ask).kind)
        VStack(alignment: .leading, spacing: 10) {
            fact("A thing with a barcode is looked up at \(PictureLookUp.name) by the barcode and nothing else.")
            fact("For the rest, \(searcher ?? "the brain you search the web with") finds the page of each. It is sent the range's name, each thing's name and its maker's number, with Web search on.")
            fact("Inglenook then opens that page for its picture and its price, only on sites you agree to by name.")
            fact("Nobody is sent whose collection it is, a price, a note or what you've bought.")
            fact("The pictures are saved encrypted on this device, never linked to, so nothing is asked for when you look at them. They are never shared, and your own photos are never replaced.")
        }
    }

    private func fact(_ words: String) -> some View {
        Label { Text(words).foregroundStyle(Color.primary) } icon: { Image(systemName: "checkmark").foregroundStyle(Brand.tileInk) }
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: Looking through it

/// Everything found on one screen: a picture, a name and a number for each, with what changed said on it.
private struct CollectionReviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let job: CollectionJob
    /// The button, where it belongs in the page: at the largest text sizes.
    let foot: AnyView?
    /// The one whose corrected name isn't right, while the range is searched for another.
    @State private var changing: CollectionReview.Row?

    var body: some View {
        if let review = job.review {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(review.statusWords).font(.headline).foregroundStyle(Color.primary).accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("collection-job-status")
                    if let source = review.sourceWords { Text(source).foregroundStyle(Brand.inkMuted) }
                    if review.rows.contains(where: \.hasChange) || !review.toChoose.isEmpty {
                        Text("Untick anything that's wrong. Nothing changes until you tap the button.").foregroundStyle(Brand.inkMuted)
                    }
                    if let missing = review.missingWords { Text(missing).foregroundStyle(Color.primary).accessibilityIdentifier("collection-job-missing") }
                }
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
                ForEach(job.notes, id: \.self) { NoticeRow($0) }
                if let need = job.webSearchNeed { WebSearchNeedRow(words: need) }
                if let foot { foot }
                // First what needs an answer, then what was found, then what wasn't and why.
                if !review.toChoose.isEmpty {
                    Text("Which are these?").font(.headline).foregroundStyle(Color.primary).accessibilityAddTraits(.isHeader)
                    ForEach(review.toChoose) { CollectionChoiceCard(job: job, row: $0) }
                }
                LazyVGrid(columns: typeSize.isAccessibilitySize ? [GridItem(.adaptive(minimum: 260), spacing: 12, alignment: .top)]
                                                                : [GridItem(.adaptive(minimum: 150, maximum: 240), spacing: 12, alignment: .top)],
                          alignment: .leading, spacing: 16) {
                    ForEach(review.shown) { tile($0) }
                }
                if !review.without.isEmpty { CollectionWithoutSection(job: job, rows: review.without) }
                if review.rows.contains(where: \.hasChange) || !review.toChoose.isEmpty {
                    Button("Don't add any of it", role: .destructive) { model.discardCollectionJob() }
                        .frame(minHeight: 44)
                        .disabled(job.stage == .adding)
                }
            }
            .sheet(item: $changing) { RangeSearchSheet(job: job, row: $0).talksInFront() }
        }
    }

    private func tile(_ row: CollectionReview.Row) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            picture(row)
            Button { job.setOn(!row.isOn, row.id) } label: {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: row.isOn ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(row.isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(Brand.inkMuted))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
                        ForEach(Self.details(row), id: \.self) { Text($0).font(.footnote).foregroundStyle(Brand.inkMuted) }
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(([row.name] + Self.details(row)).joined(separator: ", "))
            .accessibilityValue(row.isOn ? "Ticked" : "Not ticked")
            .accessibilityHint(row.isOn ? "Leaves this one out" : "Puts this one back in")
            .accessibilityIdentifier("collection-job-row")
            if row.was != nil {
                Button("Not this one") { changing = row }
                    .font(.footnote.weight(.semibold))
                    .frame(minHeight: 44)
                    .disabled(job.trying != nil || job.stage == .adding)
                    .accessibilityLabel("Not \(row.name)")
                    .accessibilityHint("Shows what else \(row.was ?? "") may be")
            }
        }
        .opacity(row.isOn ? 1 : 0.6)
    }

    /// "Was Orkid", "New", "Number 4101, added": what is different about it, in words.
    private static func details(_ row: CollectionReview.Row) -> [String] {
        var words: [String] = []
        if let was = row.was { words.append("Was \(was)") }
        if let second = row.second { words.append("And \(second.name), added beside it") }
        if row.isNew { words.append("New") }
        if let number = row.number {
            words.append(row.isNew ? "Number \(number.value)" : "Number \(number.value), added")
        } else if let code = row.code {
            words.append(code.value)
        }
        if let price = row.price { words.append("\(price.amount) at \(price.site)") }
        // Why is in the list under these.
        if row.needsPicture, !row.hasFoundPicture { words.append("No picture yet") }
        return words
    }

    /// The picture, with what can be done about a wrong one behind it.
    @ViewBuilder private func picture(_ row: CollectionReview.Row) -> some View {
        if let found = job.pictures[row.id] {
            Menu {
                if job.hasAnother(for: row.id) {
                    Button("Try another picture", systemImage: "arrow.triangle.2.circlepath") { model.tryAnotherPicture(for: row.id) }
                }
                Button("Remove the picture", systemImage: "trash", role: .destructive) { job.removePicture(of: row.id) }
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    CutPicture(jpeg: found.jpeg, standIn: row.standIn)
                        .overlay { if job.trying == row.id { ProgressView().controlSize(.large) } }
                    Text(found.picture.fromWords).font(.footnote).foregroundStyle(Brand.inkMuted)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(job.trying != nil || job.stage == .adding)
            .accessibilityLabel("The picture of \(row.name), \(found.picture.fromWords)")
            .accessibilityHint("Shows ways to change a wrong picture")
            .accessibilityIdentifier("collection-job-picture")
        } else if let own = row.before?.picture {
            Color.clear.aspectRatio(1, contentMode: .fit)
                .overlay { CollectionPicture(picture: own, longestSide: 360, standIn: row.standIn) }
                .clipShape(.rect(cornerRadius: 14))
        } else {
            CutPicture(jpeg: nil, standIn: row.standIn)
        }
    }
}

// MARK: On the collection's page

/// One line over the things: how the job under way stands, or the way to find the pictures that are missing.
struct CollectionJobLine: View {
    @Environment(AppModel.self) private var model
    let collection: ItemCollection
    let open: (CollectionJob.Kind) -> Void

    var body: some View {
        let job = model.collectionJob, bare = collection.items.count { $0.picture == nil }
        if job.collectionID == collection.id, job.isBusy {
            Button { open(job.kind) } label: {
                Label(job.status.words, systemImage: job.status.needsYou ? "eye" : "hourglass").frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(CollectionFootButtonStyle(prominent: false))
            .accessibilityHint("Opens it")
            .accessibilityIdentifier("collection-job-line")
        } else if bare > 0 {
            Button(bare == 1 ? "Find the missing picture" : "Find \(bare) missing pictures", systemImage: "photo.badge.magnifyingglass") { open(.pictures(only: nil)) }
                .buttonStyle(CollectionFootButtonStyle(prominent: false))
                .accessibilityIdentifier("collection-find-pictures")
        }
    }
}

// MARK: Settings, Connections, Product pictures

/// The source's own screen: what goes and to whom, the switch, and the sites agreed to.
struct ProductPicturesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let sites = model.vault.pictureSites.sites
        Form {
            Section {
                Toggle("Find pictures for collections", isOn: Binding(
                    get: { model.vault.productPicturesOn },
                    set: { on in Task { await model.setGrant(Grant(access: on ? .read : .off), for: .productPictures) } }))
                    .accessibilityIdentifier("product-pictures-switch")
                ProductPictureFacts()
                ForEach(ConnectorManifest.manifest(for: .productPictures).hosts, id: \.self) { AddressRow("Barcodes go to", address: $0) }
            } footer: {
                FooterText("Off until you switch it on. Every page and picture asked for is counted in the Sent log.")
            }
            .lookRows()
            if model.vault.productPicturesOn, let problem = model.webSearchProblem {
                Section {
                    Text(problem).fixedSize(horizontal: false, vertical: true)
                    NavigationLink("Open Web search") { WebSearchSettingsView() }
                } footer: {
                    FooterText("Without it, only things with a barcode can be looked up.")
                }
                .lookRows()
            }
            Section {
                if sites.isEmpty { Text("None yet. You're asked the first time a picture is found at one.").foregroundStyle(Brand.inkMuted) }
                ForEach(sites) { site in
                    Toggle(isOn: Binding(get: { site.allowed }, set: { on in model.update { $0.pictureSites.set(site.name, allowed: on) } })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(site.name)
                            Text("Chosen \(PriceCheck.dayText(site.decided))").font(.footnote).foregroundStyle(Brand.inkMuted)
                        }
                    }
                }
                .onDelete { places in
                    let names = places.map { sites[$0].name }
                    model.update { vault in names.forEach { vault.pictureSites.forget($0) } }
                }
            } header: {
                SectionHeader("Sites it may ask")
            } footer: {
                FooterText("Switch one off and it isn't asked again. Swipe to forget one, and you're asked about it next time. Pictures and prices you kept stay.")
            }
            .lookRows()
        }
        .pushedTitle("Product pictures")
        .lookPage()
    }
}

/// Where a looked-up picture is from, with its licence and a link to its page, as Open Products Facts asks.
struct PictureCredit: View {
    let picture: ItemPicture

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("From \(PictureLookUp.name), \(PictureLookUp.licence).")
                .font(.footnote)
                .foregroundStyle(Brand.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            if let page = PictureLookUp.page(for: picture) {
                Link("See it there", destination: page)
                    .accessibilityHint("Opens its page at \(PictureLookUp.name) in your browser")
            }
        }
    }
}
