import InglenookCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// Collections (Michael, 25 Dec 2026): what someone has, wants and still needs, on their page in People.
// Added by barcode, by words or from a photo of a shelf, read on this device and confirmed; the picture
// is never kept. "Bought" is yours alone and never on a screen meant for them.

/// On a person's page: their collections, and a way to start one.
struct PersonCollectionsSection: View {
    @Environment(AppModel.self) private var model
    let profile: FamilyProfile
    @State private var newName = ""

    var body: some View {
        AskToBuildSection(build: .collection(owner: profile.name, named: nil))
        Section {
            ForEach(model.collections(for: profile)) { collection in
                NavigationLink { CollectionView(collectionID: collection.id) } label: {
                    ValueRow(collection.name, value: "\(collection.items.filter { $0.state == .have }.count) of \(collection.items.count)")
                }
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

/// Fix: one tap and no words to think of (Michael, 28 Dec 2026). AI looks at what is there, puts the names
/// right and adds the rest of the range, as a draft to read and confirm on this page.
private struct FixCollectionSection: View {
    @Environment(AppModel.self) private var model
    let collection: ItemCollection
    @State private var ask = InlineAsk()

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

/// One collection: what is wanted, still needed and had, with "has she got this?" at the top.
struct CollectionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let collectionID: ItemCollection.ID
    @State private var asked = ""
    @State private var answer: String?
    @State private var newItem = ""
    @State private var photo: PhotosPickerItem?
    @State private var importing = false
    @State private var reading = false
    @State private var found: Found?
    @State private var error: String?
    @State private var confirmingDelete = false
    @State private var search = ""
    /// Pictures or a list. Pictures to start with once anything has one.
    @State private var asPictures: Bool?
    @State private var opened: CollectionItem.ID?
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The collection as it was before the last scan, for one Undo.
    @State private var before: ItemCollection?
    /// And as that scan left it: Undo goes once anything else has changed, so it takes back only the scan.
    @State private var afterScan: ItemCollection?
    /// A barcode nothing here knows, waiting for the name on the box.
    @State private var unknown: ProductCode?
    @State private var boxName = ""
    #if os(iOS)
    @State private var scanning: Scan?
    private enum Scan: String, Identifiable { case has, add; var id: String { rawValue } }
    #endif

    /// What a shelf photo showed, to confirm.
    struct Found: Identifiable {
        let id = UUID()
        let drafts: [CollectionDraft]
    }

    private var collection: ItemCollection? { model.vault.collections.collections.first { $0.id == collectionID } }

    var body: some View {
        if let collection {
            list(collection)
        } else {
            Text("This collection has been deleted.").navigationTitle("Collection")
        }
    }

    private func list(_ collection: ItemCollection) -> some View {
        List {
            Section {
                AddRow("Has \(collection.owner) got this?", text: $asked, addLabel: "Look it up", fieldLabel: "A name or a code to look up") {
                    ask(asked, collection)
                    asked = ""
                }
                #if os(iOS)
                if BarcodeScanner.canScan { Button("Scan it in the shop", systemImage: "barcode.viewfinder") { scanning = .has } }
                #endif
                if let answer { NoticeRow(answer) }
                if let before, afterScan == collection {
                    Button("Undo", systemImage: "arrow.uturn.backward") {
                        model.update { $0.collections.update(before) }
                        self.before = nil
                        answer = nil
                    }
                }
            } footer: {
                FooterText("You can also ask what's missing under £25.")
            }
            .lookRows()
            FixCollectionSection(collection: collection)
            let shown = collection.items(searching: search)
            if !collection.items.isEmpty, !typeSize.isAccessibilitySize {
                Section {
                    Picker("Show as", selection: Binding(get: { showsPictures(collection) }, set: { asPictures = $0 })) {
                        Text("Pictures").tag(true)
                        Text("List").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                .lookRows()
            }
            group("Wanted", shown.filter { $0.state == .want }, collection)
            group("Still needed", shown.filter { $0.state == .missing }, collection)
            group("Has", shown.filter { $0.state == .have }, collection)
            if shown.isEmpty, !collection.items.isEmpty {
                Section { Text("Nothing here called \u{201C}\(search)\u{201D}.").foregroundStyle(Brand.inkMuted) }
                .lookRows()
            }
            adding(collection)
            Section {
                ShareLink("Export as a spreadsheet", item: CollectionBook(collections: [collection]).exportCSV())
                Button("Delete this collection", role: .destructive) { confirmingDelete = true }
            } footer: {
                FooterText("The export holds what you marked bought, so don't send it to \(collection.owner).")
            }
            .lookRows()
        }
        .lookPage()
        .pushedTitle(collection.name)
        .navigationDestination(item: $opened) { CollectionItemView(itemID: $0, collectionID: collectionID) }
        .searchable(text: $search, prompt: "A name or a code")
        .alert("What does the box say?", isPresented: Binding(get: { unknown != nil }, set: { if !$0 { unknown = nil } }), presenting: unknown) { code in
            TextField("The name on the box", text: $boxName)
            Button("Add") { addNamed(boxName, code, collection) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This barcode isn't on the list, and a barcode doesn't say what it is. If the name is on the list already, Inglenook marks that one.")
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            Task { await readShelf(item, collection) }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf]) { result in
            Task { await readCatalogue(result, collection) }
        }
        .sheet(item: $found) { FoundItemsView(drafts: $0.drafts, collectionID: collectionID) }
        #if os(iOS)
        .sheet(item: $scanning) { scan in
            NavigationStack {
                BarcodeScanner { code in
                    scanning = nil
                    if scan == .has { ask(code, collection) } else { addScanned(code, collection) }
                }
                .ignoresSafeArea()
                .navigationTitle("Scan a barcode")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { scanning = nil } } }
            }
        }
        #endif
        .confirmationDialog("Delete \(collection.name)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                model.update { $0.collections.delete(collectionID) }
                dismiss()
            }
        } message: {
            Text("Everything in it goes. This can't be undone.")
        }
    }

    @ViewBuilder private func group(_ title: String, _ items: [CollectionItem], _ collection: ItemCollection) -> some View {
        if !items.isEmpty {
            Section {
                if showsPictures(collection) {
                    // Not a LazyVGrid: inside a list row it was measured short, and the line under
                    // each name was cut off by the card (28 Dec 2026).
                    TileGrid(minimum: 104, maximum: 180, spacing: 12, rowSpacing: 16) {
                        ForEach(items) { item in
                            Button { opened = item.id } label: { CollectionTile(item: item, detail: detail(item)) }
                                .buttonStyle(.plain)
                                .accessibilityHint("Opens it")
                        }
                    }
                    .padding(.vertical, 4)
                } else {
                ForEach(items) { item in
                    Menu {
                        Button("Open", systemImage: "photo") { opened = item.id }
                        Button("Has it") { set(.have, item) }
                        Button("Wants it") { set(.want, item) }
                        Button("Still needs it") { set(.missing, item) }
                        if item.state != .have {
                            Button(item.bought == nil ? "I've bought it, just for me to see" : "I haven't bought it") { toggleBought(item) }
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).foregroundStyle(Color.primary)
                            let detail = detail(item)
                            if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(Brand.inkMuted) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .accessibilityElement(children: .combine)
                    }
                    .accessibilityHint("Changes whether they have it")
                }
                .onDelete { offsets in
                    let ids = offsets.map { items[$0].id }
                    model.update { vault in ids.forEach { vault.collections.deleteItem($0, from: collectionID) } }
                }
                }
            } header: {
                SectionHeader(title)
            }
            .lookRows()
        }
    }

    private func detail(_ item: CollectionItem) -> String {
        [item.code?.value, item.count.flatMap { $0 > 1 ? "\($0) of them" : nil }, item.pricePence.map(GiftPrice.text), item.bought == nil ? nil : "Bought by you"].compactMap { $0 }.joined(separator: ", ")
    }

    private func adding(_ collection: ItemCollection) -> some View {
        Section {
            AddRow("Add something they have", text: $newItem, addLabel: "Add it", fieldLabel: "Something they have") {
                add(name: newItem, state: .have, collection)
                newItem = ""
            }
            #if os(iOS)
            if BarcodeScanner.canScan { Button("Scan what they have", systemImage: "barcode.viewfinder") { scanning = .add } }
            #endif
            PhotosPicker(selection: $photo, matching: .images) {
                Label(reading ? "Reading" : "Read a photo of the shelf", systemImage: "text.viewfinder")
            }
            .disabled(reading || collection.items.isEmpty)
            Button("Make a checklist from a catalogue", systemImage: "doc.text") { importing = true }
                .disabled(reading)
            if let error { NoticeRow(error, kind: .warning) }
        } header: {
            SectionHeader("Add")
        } footer: {
            FooterText("Pictures and catalogues are read on this device and not kept. A photo is matched against the list, so make the checklist first.")
        }
        .lookRows()
    }

    /// The largest text sizes always have the list, where a name has the whole width.
    private func showsPictures(_ collection: ItemCollection) -> Bool {
        !typeSize.isAccessibilitySize && (asPictures ?? collection.items.contains { $0.picture != nil })
    }

    // MARK: Doing

    private func ask(_ words: String, _ collection: ItemCollection) {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        let book = CollectionBook(collections: [collection])
        // "What's missing under £25?" is a question about the list, not a thing on it.
        if let budget = CollectionAnswers.budget(in: words) {
            answer = CollectionAnswers.missing(owner: collection.owner, under: budget, in: book)
        } else {
            answer = CollectionAnswers.has(words, owner: collection.owner, in: book)
        }
    }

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

    /// Something typed: the item it already is, or a new one.
    private func add(name: String, state: CollectionItem.State, _ collection: ItemCollection) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if let known = collection.item(matching: name) { return set(state, known) }
        var changed = collection
        guard changed.items.count < ItemCollection.maxItems else { return error = "This collection is full." }
        changed.items.append(CollectionItem(name: name, state: state))
        model.update { $0.collections.update(changed) }
    }

    private func addScanned(_ scanned: String, _ collection: ItemCollection) {
        guard let code = ProductCode(scanned) else { return error = "That barcode couldn't be read. Try again, or add it by name." }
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
        answer = "Marked \(known.name) as one \(collection.owner) has."
            + (likely ? " It was matched by its number, \(known.code?.value ?? ""), inside the barcode, so check that's right." : "")
    }

    /// A box nothing knew, by the name on it: the one on the list with that name, or a new one.
    private func addNamed(_ name: String, _ code: ProductCode, _ collection: ItemCollection) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var changed = collection
        if let known = collection.item(matching: name) {
            changed.scanned(known.id, as: code)
            answer = "Marked \(known.name) as one \(collection.owner) has."
        } else {
            guard changed.items.count < ItemCollection.maxItems else { return error = "This collection is full." }
            changed.items.append(CollectionItem(name: name, state: .have, barcode: code))
            answer = "Added \(name). Open it to add a picture."
        }
        before = collection
        model.update { $0.collections.update(changed) }
        afterScan = self.collection
    }

    private func readShelf(_ item: PhotosPickerItem, _ collection: ItemCollection) async {
        reading = true
        error = nil
        defer { reading = false }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw CaptureImageText.Failure.noText }
            guard data.count <= CaptureHandover.maxFileBytes else { return error = CaptureHandover.Problem.tooLarge.message }
            let lines = try await CaptureImageText.text(in: data).split(whereSeparator: \.isNewline).map(String.init)
            let drafts = CollectionReading.shelf(lines, owner: collection.owner, in: CollectionBook(collections: [collection]))
            if drafts.isEmpty {
                error = "Nothing in that picture is on this list."
            } else {
                found = Found(drafts: drafts)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func readCatalogue(_ result: Result<URL, Error>, _ collection: ItemCollection) async {
        reading = true
        error = nil
        defer { reading = false }
        do {
            let url = try result.get()
            let opened = url.startAccessingSecurityScopedResource()
            defer { if opened { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            guard data.count <= CaptureHandover.maxFileBytes else { return error = CaptureHandover.Problem.tooLarge.message }
            let entries = Catalogue.entries(in: try await CapturePDFText.text(in: data))
            guard !entries.isEmpty else { return error = "Inglenook found no names with product codes in that catalogue." }
            var changed = collection
            for entry in entries where changed.items.count < ItemCollection.maxItems && changed.item(matching: entry.code.value) == nil {
                changed.items.append(CollectionItem(name: entry.name, code: entry.code, pricePence: entry.pricePence))
            }
            changed.catalogue = url.lastPathComponent
            model.update { $0.collections.update(changed) }
            answer = "Read \(entries.count) things from the catalogue."
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// What a photo of a shelf showed that is on the list: each to confirm, all on to start with.
private struct FoundItemsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let drafts: [CollectionDraft]
    let collectionID: ItemCollection.ID
    @State private var left: Set<Int> = []

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(Array(drafts.enumerated()), id: \.offset) { index, draft in
                        Toggle(draft.name, isOn: Binding(get: { !left.contains(index) },
                                                         set: { on in if on { left.remove(index) } else { left.insert(index) } }))
                    }
                } footer: {
                    FooterText("Check them against the shelf. The picture was read on this device and isn't kept.")
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle("On the shelf")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("They have \(drafts.count - left.count)") {
                        let chosen = drafts.enumerated().filter { !left.contains($0.offset) }.map(\.element)
                        model.update { vault in chosen.forEach { vault.collections.apply($0) } }
                        dismiss()
                    }
                    .disabled(left.count == drafts.count)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 400, minHeight: 360)
        #endif
    }
}
