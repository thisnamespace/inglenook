import InglenookCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// Collections (Michael, 25 Dec 2026): what someone has, wants and still needs. Laid out as the design he
// chose on 27 Dec 2026: the pictures first, how complete it is over them, and everything that changes a
// collection behind Add and More. Added by barcode, by words or from a photo of a shelf, read on this device:
// what it is sure of in one go with Undo, and the rest asked about. That photo is never kept. "Bought" is yours alone and never on a screen meant for them.

/// On a person's page: their collections, each with a few of its pictures, and a way to start one.
struct PersonCollectionsSection: View {
    @Environment(AppModel.self) private var model
    let profile: FamilyProfile
    @State private var newName = ""

    var body: some View {
        AskToBuildSection(build: .collection(owner: profile.name, named: nil))
        Section {
            ForEach(model.collections(for: profile)) { collection in
                NavigationLink { CollectionView(collectionID: collection.id) } label: { CollectionShelfRow(collection: collection) }
            }
            AddRow("Such as Lego or stickers", text: $newName, addLabel: "Add the collection", fieldLabel: "A new collection") {
                let collection = ItemCollection(name: newName, owner: profile.name, profileID: profile.id)
                guard !collection.name.isEmpty else { return }
                model.update { vault in _ = vault.collections.add(collection, profiles: vault.profiles) }
                newName = ""
            }
        } header: {
            SectionHeader("Collections")
        } footer: {
            FooterText("What \(profile.name) has, wants and still needs. No AI sees what is in them, except the names and numbers in one when you tap Fix on its page.")
        }
        .lookRows()
    }
}

/// Everyone's collections as a shelf of pictures, for Around the house, with a filter for whose they are.
struct AllCollectionsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var widthClass
    /// An iPad's or a Mac's window: covers big enough to look at, and not a phone's in a corner of it.
    private var isRoomy: Bool { widthClass != .compact }
    /// Whose, or nil for everyone's.
    @State private var who: String?
    @State private var starting = false
    @State private var lookingUp = false
    /// The one just started, opened straight away.
    @State private var opened: ItemCollection.ID?

    private var all: [ItemCollection] {
        model.vault.collections.collections.sorted { ($0.owner, $0.name) < ($1.owner, $1.name) }
    }

    var body: some View {
        let owners = Array(Set(all.map(\.owner))).sorted()
        let shown = all.filter { who == nil || $0.owner == who }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if all.isEmpty {
                    EmptyState(title: "No collections yet", systemImage: "square.stack.3d.up",
                               message: "Lego, stickers, records: what someone has, what they'd like and what's still to find.")
                    Button("Start one", systemImage: "plus") { starting = true }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .frame(maxWidth: .infinity)
                } else {
                    if owners.count > 1 {
                        CollectionChips(choices: [nil] + owners.map(Optional.some), chosen: who, label: "Whose") { who = $0 } title: { $0 ?? "Everyone" }
                    }
                    // At the largest text a cover is at least 300 points wide: one column on an iPhone, and
                    // more on an iPad, where one column made a cover fill the screen (29 Dec 2026).
                    LazyVGrid(columns: typeSize.isAccessibilitySize ? [GridItem(.adaptive(minimum: 300), spacing: 12, alignment: .top)] : [GridItem(.adaptive(minimum: isRoomy ? 220 : 150, maximum: isRoomy ? 340 : 280), spacing: isRoomy ? 20 : 12, alignment: .top)],
                              alignment: .leading, spacing: 20) {
                        ForEach(shown) { collection in
                            NavigationLink { CollectionView(collectionID: collection.id) } label: {
                                CollectionShelfCard(collection: collection, showsOwner: who == nil && owners.count > 1)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if typeSize.isAccessibilitySize { lookUpButton }
                }
            }
            .collectionPage()
        }
        .background(Brand.page.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !all.isEmpty, !typeSize.isAccessibilitySize { CollectionFootBar { lookUpButton } }
        }
        .navigationTitle("Collections")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New collection", systemImage: "plus") { starting = true }
            }
        }
        .navigationDestination(item: $opened) { CollectionView(collectionID: $0) }
        .sheet(isPresented: $starting) { NewCollectionSheet { opened = $0 }.talksInFront() }
        .sheet(isPresented: $lookingUp) { CollectionLookUpView(owner: who, collectionID: nil).talksInFront() }
    }

    private var lookUpButton: some View {
        Button(who.map { "Has \($0) got it?" } ?? "Have we got it?", systemImage: "barcode.viewfinder") { lookingUp = true }
            .buttonStyle(CollectionFootButtonStyle(prominent: true))
            .accessibilityIdentifier("collections-look-up")
    }
}

/// Fix: one tap and no words to think of (Michael, 28 Dec 2026). AI looks at what is there, puts the names
/// right and adds the rest of the range, as a draft to read and confirm. In a sheet of its own, which asks as
/// it opens, so the tap on Fix is the only one there is.
struct FixCollectionSheet: View {
    @Environment(AppModel.self) private var model
    let collectionID: ItemCollection.ID

    var body: some View {
        NavigationStack {
            List {
                if let collection = model.vault.collections.collections.first(where: { $0.id == collectionID }) {
                    FixCollectionSection(collection: collection)
                }
            }
            .lookPage()
            .navigationTitle("Fix")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { CloseToolbarItem() }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 420)
        #endif
    }
}

struct FixCollectionSection: View {
    @Environment(AppModel.self) private var model
    let collection: ItemCollection
    @State private var ask = InlineAsk()
    @State private var asked = false

    var body: some View {
        if model.brainAvailable(for: .ask) {
            let allowed = model.vault.policy.allows(.write, on: .profiles)
            Section {
                if allowed {
                    Button(collection.items.isEmpty ? "Fill it in" : "Fix", systemImage: "wand.and.sparkles") {
                        ask.start(CollectionBuild.fixPrompt(collection), for: .ask, model: model)
                    }
                    .disabled(ask.isWorking)
                    .accessibilityIdentifier("collection-fix")
                    // Once, as the sheet opens: the tap that opened it was the ask.
                    .task {
                        guard !asked else { return }
                        asked = true
                        if case .idle = ask.phase { ask.start(CollectionBuild.fixPrompt(collection), for: .ask, model: model) }
                    }
                    .hosts(ask, model: model)
                    InlineAskRows(ask: ask, into: collection.name)
                } else {
                    NavigationLink("Let AI fix this") { ConnectorView(manifest: ConnectorManifest.manifest(for: .profiles)) }
                }
            } footer: {
                FooterText(allowed
                    ? "\(model.brain(for: .ask).kind.noun.capitalisedFirst) corrects the names and adds the rest of the range, for you to check first. It sees each thing's name and number, never prices, notes or what you've bought."
                    : "Choose Read and write for Profiles, and AI can correct the names and add the rest of the range, for you to check first.")
            }
            .lookRows()
        }
    }
}

/// One collection: how much of it they have, then the things themselves, as pictures or a list.
struct CollectionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let collectionID: ItemCollection.ID
    @State private var filter = CollectionFilter.all
    @State private var search = ""
    @State private var opened: CollectionItem.ID?
    @State private var sheet: Sheet?
    @State private var photo: PhotosPickerItem?
    @State private var choosingPhoto = false
    @State private var importing = false
    /// Whether that catalogue is only for its pictures.
    @State private var picturesOnly = false
    @State private var reading = false
    /// What just happened, at the foot of the screen, and whether it went wrong.
    @State private var answer: String?
    @State private var isProblem = false
    @State private var confirmingDelete = false
    @State private var deleting: CollectionItem?
    /// The collection as it was before the last scan, for one Undo.
    @State private var before: ItemCollection?
    /// And as that scan left it: Undo goes once anything else has changed, so it takes back only the scan.
    @State private var afterScan: ItemCollection?
    /// What the last photo of a shelf might show, to answer, with the part of the photo each is.
    @State private var asked: [ShelfFinds.Find] = []
    @State private var cuts: [CollectionItem.ID: Data] = [:]
    /// What that photo has marked and pictured so far, for one line and one Undo.
    @State private var shelfAdded = 0
    @State private var shelfPictures = 0
    /// The collection as that photo left it. Once anything else has changed, an answer has an Undo of its own.
    @State private var afterShelf: ItemCollection?
    /// A barcode nothing here knows, waiting for the name on the box.
    @State private var unknown: ProductCode?
    @State private var boxName = ""
    @ScaledMetric(relativeTo: .footnote) private var textScale: CGFloat = 1
    @Environment(\.horizontalSizeClass) private var widthClass
    /// Three across on an iPhone, and larger where the window is wide.
    private var tileWidth: CGFloat { (widthClass == .compact ? 104 : 150) * textScale }

    private enum Sheet: Identifiable {
        case lookUp, fix, typing, scan, pictures
        /// A catalogue to read, and whether only for its pictures.
        case catalogue(CatalogueReader.File, picturesOnly: Bool)

        var id: String {
            switch self {
            case .lookUp: "lookUp"
            case .fix: "fix"
            case .typing: "typing"
            case .scan: "scan"
            case .pictures: "pictures"
            case .catalogue: "catalogue"
            }
        }
    }

    private var collection: ItemCollection? { model.vault.collections.collections.first { $0.id == collectionID } }

    var body: some View {
        if let collection {
            page(collection)
        } else {
            Text("This collection has been deleted.").navigationTitle("Collection")
        }
    }

    private func page(_ collection: ItemCollection) -> some View {
        asking(scroll(collection), collection)
    }

    private func scroll(_ collection: ItemCollection) -> some View {
        ScrollViewReader { proxy in
            list(collection)
                // The questions are at the top, wherever the list was.
                .onChange(of: asked.count) { was, now in if now > was { withAnimation { proxy.scrollTo("shelf-questions", anchor: .top) } } }
        }
        .background(Brand.page.ignoresSafeArea())
        // Before the bar, so it floats over it and the bar stays where it is.
        .resultBanner($answer, problem: isProblem, undo: canUndo ? { undo() } : nil)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !typeSize.isAccessibilitySize { CollectionFootBar { footButtons(collection) } }
        }
        .pushedTitle(collection.name)
        .toolbar { tools(collection) }
        // Nothing left behind the filter, such as the last wanted thing found: back to all of it.
        .onChange(of: collection.filters) { _, filters in if !filters.contains(filter) { filter = .all } }
        .navigationDestination(item: $opened) { CollectionItemView(itemID: $0, collectionID: collectionID) }
    }

    @ViewBuilder private func list(_ collection: ItemCollection) -> some View {
        if layout == .table, !collection.items.isEmpty {
            // The table scrolls by itself, under what is over it.
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 14) {
                    top(collection)
                    if reading { readingNow }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                let shown = collection.items(filter, searching: search)
                if shown.isEmpty {
                    nothingFound
                    Spacer(minLength: 0)
                } else {
                    CollectionTableView(items: shown) { opened = $0 } actions: { actions($0) }
                }
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if collection.items.isEmpty {
                        empty(collection)
                    } else {
                        top(collection)
                        things(collection)
                    }
                    if reading { readingNow }
                    if typeSize.isAccessibilitySize { footButtons(collection) }
                }
                .collectionPage()
            }
        }
    }

    /// Over the things, however they are shown.
    @ViewBuilder private func top(_ collection: ItemCollection) -> some View {
        questions(collection)
        CollectionProgress(collection: collection)
        if collection.covers(1).isEmpty { noPictures }
        if collection.items.count > 6 { searchField }
        if !collection.filters.isEmpty {
            CollectionChips(choices: collection.filters, chosen: filter, label: "Show") { filter = $0 } title: {
                "\($0.title) \(collection.count($0))"
            }
        }
    }

    private var readingNow: some View { ProgressView("Reading it on this device").frame(maxWidth: .infinity) }

    private var nothingFound: some View {
        Text("Nothing here with that name or code.")
            .foregroundStyle(Brand.inkMuted)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
    }

    /// Those not answered yet, without any that has gone or been marked by hand since.
    @ViewBuilder private func questions(_ collection: ItemCollection) -> some View {
        let open = asked.filter { find in collection.items.contains { $0.id == find.id && $0.state != .have } }
        if !open.isEmpty {
            // Over a table, a few at a time: the rest follow as these are answered.
            ShelfQuestions(finds: Array(open.prefix(layout == .table ? 3 : ShelfFinds.mostAsked)), cuts: cuts, owner: collection.owner) { find, isThere in
                Task { await answered(find, isThere: isThere) }
            }
            .id("shelf-questions")
        }
    }

    /// What it asks for and what it asks about: the box's name, a photo, a catalogue, a delete.
    private func asking(_ content: some View, _ collection: ItemCollection) -> some View {
        content
            .alert("What does the box say?", isPresented: Binding(get: { unknown != nil }, set: { if !$0 { unknown = nil } }), presenting: unknown) { code in
                TextField("The name on the box", text: $boxName)
                Button("Add") { addNamed(boxName, code, collection) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("This barcode isn't on the list, and a barcode doesn't say what it is. If the name is on the list already, Inglenook marks that one.")
            }
            .photosPicker(isPresented: $choosingPhoto, selection: $photo, matching: .images)
            .onChange(of: photo) { _, item in
                guard let item else { return }
                photo = nil
                Task {
                    reading = true
                    guard let data = try? await item.loadTransferable(type: Data.self) else {
                        reading = false
                        return say(ShelfReader.Failure.unreadable.localizedDescription, problem: true)
                    }
                    await readShelf(data)
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf]) { result in
                switch result {
                case .success(let url): sheet = .catalogue(.url(url), picturesOnly: picturesOnly)
                case .failure(let error): say(error.localizedDescription, problem: true)
                }
            }
            #if DEBUG
            .task { if let photo = CollectionTestFiles.shelf(model) { await readShelf(photo) } }
            .task { if sheet == nil, let file = CollectionTestFiles.catalogue(model) { sheet = .catalogue(file, picturesOnly: false) } }
            #endif
            .sheet(item: $sheet) { shown(in: $0, collection).talksInFront() }
            // An alert, as Erase is, so there is a Cancel on an iPhone too (Michael, 29 Dec 2026).
            .alert("Delete \(collection.name)?", isPresented: $confirmingDelete) {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    model.update { $0.collections.delete(collectionID) }
                    dismiss()
                }
            } message: {
                Text("Everything in it goes, with its pictures. This can't be undone.")
            }
            .confirmationDialog("Delete \(deleting?.name ?? "this")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible, presenting: deleting) { item in
                Button("Delete", role: .destructive) { model.update { $0.collections.deleteItem(item.id, from: collectionID) } }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("Its picture goes too. This can't be undone.")
            }
    }

    @ViewBuilder private func shown(in sheet: Sheet, _ collection: ItemCollection) -> some View {
        switch sheet {
        case .lookUp: CollectionLookUpView(owner: collection.owner, collectionID: collectionID)
        case .fix: FixCollectionSheet(collectionID: collectionID)
        case .typing: CollectionTypeView(collectionID: collectionID)
        case .pictures: CollectionPicturesView(collectionID: collectionID)
        case .catalogue(let file, let picturesOnly):
            CatalogueSheet(file: file, collectionID: collectionID, picturesOnly: picturesOnly) { words, was in
                before = was
                afterScan = self.collection
                say(words)
            }
        case .scan:
            #if os(iOS)
            NavigationStack {
                BarcodeScanner { code in
                    self.sheet = nil
                    addScanned(code, collection)
                }
                .ignoresSafeArea()
                .navigationTitle("Scan a barcode")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { self.sheet = nil } } }
            }
            #else
            EmptyView()
            #endif
        }
    }

    // MARK: Drawing

    private func empty(_ collection: ItemCollection) -> some View {
        VStack(spacing: 16) {
            EmptyState(title: "Nothing in it yet", systemImage: "square.stack.3d.up",
                       message: "Scan what \(collection.owner) has, type it, or start with the whole range from a catalogue.")
            if model.brainAvailable(for: .ask) {
                Button("Fill it in with AI", systemImage: "wand.and.sparkles") { sheet = .fix }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// Until one thing has a picture: why there are none, and the quick way to add them.
    private var noPictures: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("No pictures yet").font(.headline).foregroundStyle(Color.primary)
            Text("Inglenook shows a photo you take of each thing, or its picture cut from a catalogue.")
                .font(.subheadline).foregroundStyle(Brand.inkMuted)
            Button("Add pictures", systemImage: "camera") { sheet = .pictures }
                .buttonStyle(CollectionFootButtonStyle(prominent: false))
            if collection?.codesWithoutPicture.isEmpty == false {
                Button("Pictures from a catalogue", systemImage: "doc.text.image") { importCatalogue(picturesOnly: true) }
                    .buttonStyle(CollectionFootButtonStyle(prominent: false))
            }
        }
        .homeCard(padding: 14)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Brand.inkMuted).accessibilityHidden(true)
            TextField("Name or code", text: $search)
                .plainInput()
                .submitLabel(.search)
                .accessibilityLabel("Search by name or code")
                .accessibilityIdentifier("collection-search")
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Brand.inkMuted).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear the search")
            }
        }
        .textFieldStyle(.plain)
        .padding(.leading, 12)
        .frame(minHeight: 44)
        .background(Surface.card, in: .rect(cornerRadius: 12))
    }

    @ViewBuilder private func things(_ collection: ItemCollection) -> some View {
        let shown = collection.items(filter, searching: search)
        if shown.isEmpty {
            nothingFound
        } else if showsList {
            LazyVStack(spacing: 0) {
                ForEach(shown) { item in
                    Button { opened = item.id } label: { CollectionItemRow(item: item, detail: detail(item, withState: false)) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens it")
                        .contextMenu { actions(item) }
                    if item.id != shown.last?.id { Divider().padding(.leading, 12) }
                }
            }
            .background(Surface.card, in: .rect(cornerRadius: 16))
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: tileWidth, maximum: tileWidth * 1.7), spacing: widthClass == .compact ? 10 : 16, alignment: .top)],
                      alignment: .leading, spacing: 16) {
                ForEach(shown) { item in
                    Button { opened = item.id } label: { CollectionTile(item: item, detail: detail(item, withState: true)) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens it")
                        .contextMenu { actions(item) }
                }
            }
        }
    }

    /// The largest text sizes always have the list, where a name has the whole width.
    private var showsList: Bool { layout == .list || typeSize.isAccessibilitySize }

    /// Room for a table's columns: an iPad or a Mac, not in a narrow window or at the largest text sizes.
    private var hasRoom: Bool { CollectionTableView<EmptyView>.isOffered && widthClass != .compact && !typeSize.isAccessibilitySize }
    /// As chosen under More, kept for every collection on this device.
    private var layout: CollectionLayout { model.vault.app.collectionLayout.shown(hasRoom: hasRoom) }

    /// Its code, and in the grid what is left to do about it, since there the row's own word isn't beside it.
    private func detail(_ item: CollectionItem, withState: Bool) -> String {
        let state: String? = switch item.state {
        case .have: nil
        case .want: "wanted"
        case .missing: "needed"
        }
        let parts = [item.code?.value, withState ? state : item.pricePence.map(GiftPrice.text), item.bought == nil ? nil : "bought by you"]
        let words = parts.compactMap { $0 }.joined(separator: ", ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// Held down on a thing: what would otherwise need its page.
    @ViewBuilder private func actions(_ item: CollectionItem) -> some View {
        if item.state != .have { Button("Has it", systemImage: "checkmark.circle") { set(.have, item) } }
        if item.state != .want { Button("Wants it", systemImage: "heart") { set(.want, item) } }
        if item.state != .missing { Button("Still needs it", systemImage: "circle.dashed") { set(.missing, item) } }
        if item.state != .have {
            Button(item.bought == nil ? "I've bought it, just for me to see" : "I haven't bought it", systemImage: "bag") { toggleBought(item) }
        }
        Divider()
        Button("Delete", systemImage: "trash", role: .destructive) { deleting = item }
    }

    @ViewBuilder private func footButtons(_ collection: ItemCollection) -> some View {
        if !collection.items.isEmpty {
            Button("Has \(collection.owner) got it?", systemImage: "barcode.viewfinder") { sheet = .lookUp }
                .buttonStyle(CollectionFootButtonStyle(prominent: true))
                .accessibilityIdentifier("collection-look-up")
        }
        Menu {
            #if os(iOS)
            if BarcodeScanner.canScan { Button("Scan the box", systemImage: "barcode.viewfinder") { sheet = .scan } }
            #endif
            Button("Type it", systemImage: "keyboard") { sheet = .typing }
            if !collection.withoutPicture().isEmpty {
                Button("Pictures, one after another", systemImage: "camera") { sheet = .pictures }
            }
            // A photo is matched against the list, so there has to be one.
            Button("From a photo of the shelf", systemImage: "text.viewfinder") { choosingPhoto = true }
                .disabled(collection.items.isEmpty)
            Button("The whole range, from a catalogue", systemImage: "doc.text") { importCatalogue(picturesOnly: false) }
            if !collection.codesWithoutPicture.isEmpty {
                Button("Pictures from a catalogue", systemImage: "doc.text.image") { importCatalogue(picturesOnly: true) }
            }
        } label: {
            Label("Add", systemImage: "plus")
        }
        .menuStyle(.button)
        .buttonStyle(CollectionFootButtonStyle(prominent: collection.items.isEmpty))
        .disabled(reading)
        .accessibilityIdentifier("collection-add")
    }

    @ToolbarContentBuilder private func tools(_ collection: ItemCollection) -> some ToolbarContent {
        if model.brainAvailable(for: .ask), !collection.items.isEmpty {
            ToolbarItem(placement: .primaryAction) {
                Button("Fix", systemImage: "wand.and.sparkles") { sheet = .fix }
                    .accessibilityHint("AI corrects the names and adds the rest of the range, for you to check first")
                    .accessibilityIdentifier("collection-fix-open")
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Menu("More", systemImage: "ellipsis") {
                if !typeSize.isAccessibilitySize {
                    Picker("Show as", selection: Binding(get: { layout }, set: { choice in model.update { $0.app.collectionLayout = choice } })) {
                        ForEach(CollectionLayout.offered(hasRoom: hasRoom)) { choice in
                            Label(choice.title, systemImage: choice.systemImage).tag(choice)
                        }
                    }
                    .pickerStyle(.inline)
                }
                Divider()
                ShareLink("Export, with what you've bought", item: CollectionBook(collections: [collection]).exportCSV())
                Button("Delete this collection", systemImage: "trash", role: .destructive) { confirmingDelete = true }
            }
            .accessibilityIdentifier("collection-more")
        }
    }

    private var canUndo: Bool { !isProblem && before != nil && afterScan == collection }

    private func undo() {
        guard let before else { return }
        model.update { $0.collections.update(before) }
        self.before = nil
        asked = []
        cuts = [:]
    }

    private func say(_ words: String, problem: Bool = false) {
        isProblem = problem
        answer = words
    }

    // MARK: Doing

    private func set(_ state: CollectionItem.State, _ item: CollectionItem) {
        change(item) { $0.state = state; if state == .have { $0.bought = nil } }
    }

    private func toggleBought(_ item: CollectionItem) {
        change(item) { $0.bought = $0.bought == nil ? BoughtMark(on: Date()) : nil }
    }

    private func change(_ item: CollectionItem, _ edit: (inout CollectionItem) -> Void) {
        guard var changed = collection, let index = changed.items.firstIndex(where: { $0.id == item.id }) else { return }
        edit(&changed.items[index])
        model.update { $0.collections.update(changed) }
    }

    private func addScanned(_ scanned: String, _ collection: ItemCollection) {
        guard let code = ProductCode(scanned) else { return say("That barcode couldn't be read. Try again, or type its name.", problem: true) }
        guard let known = collection.item(coded: code) else {
            boxName = ""
            return unknown = code
        }
        let likely = collection.isOnlyLikely(known, for: code)
        var changed = collection
        changed.scanned(known.id, as: code)
        before = collection
        model.update { $0.collections.update(changed) }
        afterScan = self.collection
        say("Marked \(known.name) as one \(collection.owner) has."
            + (likely ? " It was matched by its number, \(known.code?.value ?? ""), inside the barcode, so check that's right." : ""))
    }

    /// A box nothing knew, by the name on it: the one on the list with that name, or a new one.
    private func addNamed(_ name: String, _ code: ProductCode, _ collection: ItemCollection) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var changed = collection
        if let known = collection.item(matching: name) {
            changed.scanned(known.id, as: code)
            say("Marked \(known.name) as one \(collection.owner) has.")
        } else {
            guard changed.items.count < ItemCollection.maxItems else { return say("This collection is full.", problem: true) }
            changed.items.append(CollectionItem(name: name, state: .have, barcode: code))
            say("Added \(name). Open it to add a picture.")
        }
        before = collection
        model.update { $0.collections.update(changed) }
        afterScan = self.collection
    }

    /// Marks what the photo clearly shows, all at once and with one Undo, and asks about the rest. No confirm
    /// first (Michael, 29 Dec 2026): each is a thing already on the list, matched by plain code.
    private func readShelf(_ photo: Data) async {
        reading = true
        defer { reading = false }
        asked = []
        cuts = [:]
        shelfAdded = 0
        shelfPictures = 0
        guard let collection else { return }
        guard photo.count <= CaptureHandover.maxFileBytes else { return say(CaptureHandover.Problem.tooLarge.message, problem: true) }
        do {
            let shelf = try await ShelfReader.read(photo, for: collection)
            guard !shelf.finds.sure.isEmpty || !shelf.finds.unsure.isEmpty else {
                return say("Nothing Inglenook could read in that picture is on this list.", problem: true)
            }
            cuts = shelf.cuts
            before = nil
            guard await mark(Set(shelf.finds.sure.map(\.id))) else { return }
            asked = shelf.finds.unsure
            say(ShelfFinds.doneWords(added: shelfAdded, pictures: shelfPictures, asking: asked.count))
        } catch {
            say(error.localizedDescription, problem: true)
        }
    }

    private func answered(_ find: ShelfFinds.Find, isThere: Bool) async {
        asked.removeAll { $0.id == find.id }
        if isThere { guard await mark([find.id]) else { return } }
        cuts[find.id] = nil
        // The banner goes with the last No, when nothing was added.
        if shelfAdded + shelfPictures > 0 || !asked.isEmpty {
            say(ShelfFinds.doneWords(added: shelfAdded, pictures: shelfPictures, asking: asked.count))
        } else {
            answer = nil
        }
    }

    /// Marks these as had, each with its part of the photo if it has no picture. Undo goes back to before the
    /// photo, unless something else was changed in between.
    private func mark(_ ids: Set<CollectionItem.ID>) async -> Bool {
        do {
            guard let was = try await model.addPictures(cuts.filter { ids.contains($0.key) }, from: .shelfPhoto, to: collectionID, with: { $0.markHad(ids) }),
                  let now = collection else { return false }
            if before == nil || was != afterShelf {
                before = was
                shelfAdded = 0
                shelfPictures = 0
            }
            afterScan = now
            afterShelf = now
            shelfAdded += zip(was.items, now.items).count { $0.state != .have && $1.state == .have }
            shelfPictures += zip(was.items, now.items).count { $0.picture == nil && $1.picture != nil }
            if shelfAdded + shelfPictures == 0 { before = nil }
            return true
        } catch {
            say(error.localizedDescription, problem: true)
            return false
        }
    }

    private func importCatalogue(picturesOnly: Bool) {
        self.picturesOnly = picturesOnly
        importing = true
    }
}

private extension CollectionLayout {
    var systemImage: String {
        switch self {
        case .pictures: "square.grid.3x3"
        case .list: "list.bullet"
        case .table: "tablecells"
        }
    }
}
