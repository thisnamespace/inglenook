import InglenookCore
import PhotosUI
import SwiftUI

// The parts the collection screens share, from the design Michael chose on 27 Dec 2026: the shelf's covers,
// the line that says how complete one is, the filters, and the two buttons along the foot. Then the sheets
// they open: start one, type a thing in, and "Has she got it?" for the shop.

extension View {
    /// The room round a collection's page. Kept from stretching right across a wide window.
    func collectionPage() -> some View {
        self
            .frame(maxWidth: 1_000, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
    }
}

/// "Ella has 7 of 12" and "£78 to finish", over a bar. No bar without a list to measure against.
struct CollectionProgress: View {
    let collection: ItemCollection

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    words
                    Spacer(minLength: 12)
                    left
                }
                VStack(alignment: .leading, spacing: 2) {
                    words
                    left
                }
            }
            .font(.subheadline)
            if let progress = collection.progress { CollectionBar(progress: progress, height: 8) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("collection-progress")
    }

    private var words: some View {
        Text(collection.progressWords).fontWeight(.semibold).foregroundStyle(Color.primary)
    }

    @ViewBuilder private var left: some View {
        if let toFinish = collection.toFinish { Text(toFinish).foregroundStyle(Brand.inkMuted) }
    }
}

/// How much of it they have. Says nothing to VoiceOver: the words beside it do.
struct CollectionBar: View {
    let progress: Double
    let height: CGFloat

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Brand.inkMuted.opacity(0.25))
                Capsule().fill(.tint).frame(width: progress > 0 ? max(proxy.size.width * progress, height) : 0)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// A row of choices to scroll along, one of them on. At the largest text sizes it is a menu, which wraps.
struct CollectionChips<Choice: Hashable>: View {
    let choices: [Choice]
    let chosen: Choice
    let label: String
    let choose: (Choice) -> Void
    let title: (Choice) -> String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            Picker(label, selection: Binding(get: { chosen }, set: choose)) {
                ForEach(choices, id: \.self) { Text(title($0)).tag($0) }
            }
            .pickerStyle(.menu)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(choices, id: \.self) { choice in
                        let isOn = choice == chosen
                        Button { choose(choice) } label: {
                            Text(title(choice))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(isOn ? Brand.onTile : Color.primary)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 44)
                                .background(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(Surface.card), in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
            }
            .scrollClipDisabled()
            .accessibilityElement(children: .contain)
            .accessibilityLabel(label)
        }
    }
}

/// Up to three of its pictures, the first one large.
struct CollectionCover: View {
    let collection: ItemCollection
    var corner: CGFloat = 16
    var longestSide = 540

    var body: some View {
        let covers = collection.covers()
        Color.clear
            .aspectRatio(3 / 2, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    let gap: CGFloat = 3
                    let large = covers.count > 1 ? (proxy.size.width - gap) * 2 / 3 : proxy.size.width
                    HStack(spacing: gap) {
                        picture(covers.first).frame(width: large, height: proxy.size.height).clipped()
                        if covers.count > 1 {
                            VStack(spacing: gap) {
                                ForEach(covers.dropFirst()) { item in
                                    picture(item)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                        .clipped()
                                }
                            }
                        }
                    }
                }
            }
            .background(Surface.card)
            .clipShape(.rect(cornerRadius: corner))
            .accessibilityHidden(true)
    }

    private func picture(_ item: CollectionItem?) -> some View {
        // Laid over a clear box, so a picture of any shape fills its place and never pushes it wider.
        Color.clear.overlay {
            CollectionPicture(picture: item?.picture, longestSide: longestSide, standIn: item?.standIn)
        }
    }
}

/// One collection on the shelf.
struct CollectionShelfCard: View {
    let collection: ItemCollection
    let showsOwner: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CollectionCover(collection: collection)
            VStack(alignment: .leading, spacing: 2) {
                Text(collection.name).font(.headline).foregroundStyle(Color.primary)
                Text(showsOwner ? "\(collection.owner), \(collection.shortCount)" : collection.shortCount)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Brand.inkMuted)
            }
            .multilineTextAlignment(.leading)
            if let progress = collection.progress { CollectionBar(progress: progress, height: 5) }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The same in a list, on a person's page.
struct CollectionShelfRow: View {
    let collection: ItemCollection
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 12) {
            if !typeSize.isAccessibilitySize { CollectionCover(collection: collection, corner: 10, longestSide: 200).frame(width: 84) }
            VStack(alignment: .leading, spacing: 4) {
                Text(collection.name).foregroundStyle(Color.primary)
                Text(collection.shortCount).font(.subheadline.monospacedDigit()).foregroundStyle(Brand.inkMuted)
                if let progress = collection.progress { CollectionBar(progress: progress, height: 5) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The bar along the foot of a collection, over the tab bar.
struct CollectionFootBar<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 12) { content }
            .frame(maxWidth: 640)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(Brand.page)
            .overlay(alignment: .top) { Divider() }
    }
}

struct CollectionFootButtonStyle: ButtonStyle {
    let prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(prominent ? Brand.onTile : Brand.tileInk)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: prominent ? .infinity : nil, minHeight: 50)
            .background(prominent ? AnyShapeStyle(.tint) : AnyShapeStyle(Brand.tileWash), in: .rect(cornerRadius: 14))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(.rect(cornerRadius: 14))
    }
}

// MARK: Sheets

/// Whose it is and what it is, or a sentence for AI to build it from.
struct NewCollectionSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// The new one, to open.
    let made: (ItemCollection.ID) -> Void
    @State private var who: FamilyProfile.ID?
    @State private var name = ""

    var body: some View {
        let people = model.vault.profiles.people
        let person = people.first { $0.id == who } ?? people.first
        NavigationStack {
            Form {
                if let person {
                    Section {
                        Picker("Whose", selection: Binding(get: { person.id }, set: { who = $0 })) {
                            ForEach(people) { Text($0.name).tag($0.id) }
                        }
                        TextField("Such as Lego or stickers", text: $name)
                            .accessibilityLabel("What they collect")
                            .onSubmit { start(person) }
                    }
                    .lookRows()
                    AskToBuildSection(build: .collection(owner: person.name, named: nil))
                } else {
                    EmptyState(title: "Nobody to give it to yet", systemImage: "person.2",
                               message: "Add your family in Settings, People, then start a collection for one of them.")
                }
            }
            .lookPage()
            .navigationTitle("New collection")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                CloseToolbarItem()
                if let person {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Start") { start(person) }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 380)
        #endif
    }

    private func start(_ person: FamilyProfile) {
        let collection = ItemCollection(name: name, owner: person.name, profileID: person.id)
        guard !collection.name.isEmpty else { return }
        model.update { vault in _ = vault.collections.add(collection, profiles: vault.profiles) }
        dismiss()
        if model.vault.collections.collections.contains(where: { $0.id == collection.id }) { made(collection.id) }
    }
}

/// One thing typed in, with its code if it has one. It stays open, for adding several.
struct CollectionTypeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let collectionID: ItemCollection.ID
    @State private var name = ""
    @State private var code = ""
    @State private var state = CollectionItem.State.have
    @State private var added: String?
    @State private var problem: String?
    /// What the name typed may be, on the list already, to answer before it is added as something new.
    @State private var near: [CollectionItem] = []
    @FocusState private var naming: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name).focused($naming).onSubmit { add() }
                        .onChange(of: name) { near = [] }
                        .accessibilityIdentifier("collection-type-name")
                    TextField("Code, such as FS-53", text: $code).plainInput().onSubmit { add() }
                        .accessibilityIdentifier("collection-type-code")
                    Picker("They", selection: $state) {
                        Text("Have it").tag(CollectionItem.State.have)
                        Text("Want it").tag(CollectionItem.State.want)
                        Text("Still need it").tag(CollectionItem.State.missing)
                    }
                    Button("Add", systemImage: "plus") { add() }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("collection-type-add")
                    if !near.isEmpty {
                        DidYouMean(items: near, asTyped: name.trimmingCharacters(in: .whitespacesAndNewlines), choose: { mark($0) }, keep: { add(asTyped: true) })
                    }
                    if let added { NoticeRow(added, kind: .done) }
                    if let problem { NoticeRow(problem, kind: .warning) }
                } footer: {
                    FooterText("The code is optional: the number on the box, or on the thing itself. If it is on the list already, that one is changed.")
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle("Add by name")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { naming = true }
        }
        #if os(macOS)
        .frame(minWidth: 400, minHeight: 320)
        #endif
    }

    /// One of the things it may be: marked, and the name typed is remembered for it.
    private func mark(_ item: CollectionItem) {
        let typed = name
        guard var collection = model.vault.collections.collections.first(where: { $0.id == collectionID }),
              let index = collection.items.firstIndex(where: { $0.id == item.id }) else { return }
        collection.items[index].state = state
        if state == .have { collection.items[index].bought = nil }
        if let read = ProductCode(printed: code.trimmingCharacters(in: .whitespaces)), collection.items[index].code == nil { collection.items[index].code = read }
        collection.remember(typed, as: item.id)
        model.update { $0.collections.update(collection) }
        added = "\(item.name) is marked."
        clear()
    }

    private func clear() {
        near = []
        name = ""
        code = ""
        naming = true
    }

    /// - Parameter asTyped: the nearest things on the list were shown, and it is none of them.
    private func add(asTyped: Bool = false) {
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines), typedCode = code.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty, var collection = model.vault.collections.collections.first(where: { $0.id == collectionID }) else { return }
        added = nil
        problem = nil
        let read = ProductCode(printed: typedCode)
        guard typedCode.isEmpty || read != nil else {
            return problem = "A code is up to 12 letters and numbers with at least one number, or a barcode."
        }
        // Its code first: two things may share a name, but not a number.
        let known = read.flatMap(collection.item(coded:)) ?? collection.item(matching: typed)
        if let known, let index = collection.items.firstIndex(where: { $0.id == known.id }) {
            collection.items[index].state = state
            if state == .have { collection.items[index].bought = nil }
            if let read, collection.items[index].code == nil { collection.items[index].code = read }
            added = "\(known.name) was on the list, and is now marked."
        } else {
            // A rough name for something that is there is asked about, and never added beside it unasked.
            if !asTyped, read == nil {
                near = collection.suggestions(for: typed)
                guard near.isEmpty else { return }
            }
            guard collection.items.count < ItemCollection.maxItems else { return problem = "This collection is full." }
            let item = CollectionItem(name: typed, code: read, state: state)
            collection.items.append(item)
            added = "Added \(item.name)."
        }
        model.update { $0.collections.update(collection) }
        clear()
    }
}

/// A picture for each thing that has none, one after another: its name, then a photo or Skip, and the next
/// comes up by itself. Kept as every collection picture is, and sent to no AI.
struct CollectionPicturesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let collectionID: ItemCollection.ID
    @State private var passed: Set<CollectionItem.ID> = []
    @State private var chosen: PhotosPickerItem?
    /// The thing the camera or the picker was opened for, so a photo never lands on the one after it.
    @State private var taking: CollectionItem?
    @State private var working = false
    @State private var added = 0
    @State private var problem: String?

    var body: some View {
        let collection = model.vault.collections.collections.first { $0.id == collectionID }
        let left = collection?.withoutPicture(skipping: passed) ?? []
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let item = left.first {
                        Text(left.count == 1 ? "The last one" : "\(left.count) to go").font(.subheadline).foregroundStyle(Brand.inkMuted)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).font(.title2.bold()).foregroundStyle(Color.primary)
                            Text([item.code?.value, item.stateWords].compactMap { $0 }.joined(separator: ", "))
                                .font(.subheadline.monospacedDigit()).foregroundStyle(Brand.inkMuted)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("collection-pictures-item")
                        if working { ProgressView("Adding the picture").frame(maxWidth: .infinity) }
                        if let problem { NoticeRow(problem, kind: .problem) }
                        buttons(item).disabled(working)
                    } else {
                        EmptyState(title: added > 0 ? "\(added) \(added == 1 ? "picture" : "pictures") added" : "Nothing left to photograph",
                                   systemImage: "checkmark.circle", message: "You can change any of them on its own page.")
                    }
                }
                .collectionPage()
            }
            .background(Brand.page.ignoresSafeArea())
            .navigationTitle("Add pictures")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .onChange(of: chosen) { _, picked in
            guard let picked, let item = left.first else { return }
            chosen = nil
            Task {
                if let photo = try? await picked.loadTransferable(type: Data.self) { await add(photo, to: item) } else {
                    problem = "Inglenook couldn't read that picture. Try another one."
                }
            }
        }
        #if os(iOS)
        .fullScreenCover(item: $taking) { item in
            PhotoTaker { photo in
                taking = nil
                if let photo { Task { await add(photo, to: item) } }
            }
            .ignoresSafeArea()
        }
        #else
        .frame(minWidth: 420, minHeight: 360)
        #endif
    }

    @ViewBuilder private func buttons(_ item: CollectionItem) -> some View {
        #if os(iOS)
        if PhotoTaker.canTake {
            Button("Take a photo", systemImage: "camera") { taking = item }
                .buttonStyle(CollectionFootButtonStyle(prominent: true))
        }
        #endif
        PhotosPicker(selection: $chosen, matching: .images) {
            Label("Choose a photo", systemImage: "photo.on.rectangle").frame(maxWidth: .infinity)
        }
        .buttonStyle(CollectionFootButtonStyle(prominent: false))
        Button("Skip") {
            problem = nil
            passed.insert(item.id)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .accessibilityHint("Shows the next one")
    }

    private func add(_ photo: Data, to item: CollectionItem) async {
        working = true
        defer { working = false }
        problem = nil
        do {
            try await model.setPicture(photo, on: item.id, in: collectionID)
            added += 1
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// "Has she got it?", in the shop: scan the box or type a few letters, and the answer is the largest thing on
/// the screen. Under it, what is still to find for a round amount. Plain code: no AI and no network.
struct CollectionLookUpView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Whose to look in, or nil for everyone's.
    let owner: String?
    /// The one collection it was opened from, if it was.
    let collectionID: ItemCollection.ID?
    /// Words already typed, for a shot of an answer.
    var startWords = ""
    @State private var words = ""
    /// A barcode the camera read, until something is typed.
    @State private var scanned: String?
    @State private var scanning = false
    @State private var budget: Int?

    private var collections: [ItemCollection] {
        model.vault.collections.collections.filter { collection in
            collectionID.map { $0 == collection.id } ?? (owner == nil || collection.owner == owner)
        }
    }

    var body: some View {
        let found = scanned.map { CollectionLookUp($0, in: collections, scanned: true) } ?? CollectionLookUp(words, in: collections)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    asking
                    answer(found)
                    if found.budgetPence == nil, scanned == nil, words.isEmpty { toFind }
                }
                .collectionPage()
            }
            .background(Brand.page.ignoresSafeArea())
            .navigationTitle(owner.map { "Has \($0) got it?" } ?? "Have we got it?")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { CloseToolbarItem() }
            .onAppear { if words.isEmpty, !startWords.isEmpty { words = startWords } }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 480)
        #endif
    }

    private var canScan: Bool {
        #if os(iOS)
        BarcodeScanner.canScan
        #else
        false
        #endif
    }

    private var asking: some View {
        VStack(spacing: 12) {
            #if os(iOS)
            if scanning {
                BarcodeScanner { code in
                    scanning = false
                    words = ""
                    scanned = code
                }
                .frame(height: 260)
                .clipShape(.rect(cornerRadius: 16))
                .overlay(alignment: .bottom) {
                    Text("Point at the barcode")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.regularMaterial, in: Capsule())
                        .padding(12)
                }
            }
            if BarcodeScanner.canScan {
                Button(scanning ? "Stop scanning" : scanned == nil ? "Scan the box" : "Scan another", systemImage: "barcode.viewfinder") {
                    scanned = nil
                    scanning.toggle()
                }
                .buttonStyle(CollectionFootButtonStyle(prominent: !scanning))
            }
            #endif
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Brand.inkMuted).accessibilityHidden(true)
                TextField(canScan ? "Or type a name or a code" : "A name or a code", text: $words)
                    .textFieldStyle(.plain)
                    .plainInput()
                    .submitLabel(.search)
                    .accessibilityLabel("A name or a code to look up")
                    .accessibilityIdentifier("collection-look-up-words")
                    .onChange(of: words) { _, new in
                        guard !new.isEmpty else { return }
                        scanned = nil
                        scanning = false
                    }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Surface.card, in: .rect(cornerRadius: 12))
        }
    }

    @ViewBuilder private func answer(_ found: CollectionLookUp) -> some View {
        if let words = found.answer, let match = found.matches.first {
            large(words, match)
        } else if let pence = found.budgetPence {
            grid("Still to find under \(GiftPrice.text(pence))", found.matches)
        } else if found.isGuess {
            DidYouMean(items: found.matches.map(\.item)) { item in
                guard let match = found.matches.first(where: { $0.item.id == item.id }) else { return }
                meant(match)
            }
        } else if !found.matches.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(found.matches.enumerated()), id: \.offset) { index, match in
                    if index > 0 { Divider().padding(.leading, 12) }
                    NavigationLink { CollectionItemView(itemID: match.item.id, collectionID: match.collectionID) } label: {
                        CollectionItemRow(item: match.item, detail: place(match))
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(Surface.card, in: .rect(cornerRadius: 16))
        } else if scanned != nil {
            Text("That barcode isn't on the list. A barcode doesn't say what it is, so try the name or the number on the box.")
                .foregroundStyle(Brand.inkMuted)
        } else if !words.trimmingCharacters(in: .whitespaces).isEmpty {
            Text("Nothing on the list with that name or code.").foregroundStyle(Brand.inkMuted)
        }
    }

    /// What was typed is this one: remembered, so the same words answer straight away, and answered now.
    private func meant(_ match: CollectionLookUp.Match) {
        let typed = words
        model.update { vault in
            guard var changed = vault.collections.collections.first(where: { $0.id == match.collectionID }) else { return }
            changed.remember(typed, as: match.item.id)
            vault.collections.update(changed)
        }
        words = match.item.name
    }

    private func large(_ words: String, _ match: CollectionLookUp.Match) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
        return VStack(alignment: .leading, spacing: 12) {
            NavigationLink { CollectionItemView(itemID: match.item.id, collectionID: match.collectionID) } label: {
                layout {
                    CollectionSquare(item: match.item).frame(width: 112)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(words).font(.title2.bold()).foregroundStyle(Color.primary)
                        Text(match.item.name).font(.headline).foregroundStyle(Color.primary)
                        Text(place(match)).font(.subheadline.monospacedDigit()).foregroundStyle(Brand.inkMuted)
                    }
                    .multilineTextAlignment(.leading)
                    // Wraps in full: at the largest text the answer was cut to "No, Percy still…" (29 Dec 2026).
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("collection-look-up-answer")
            if match.item.state != .have {
                Button(match.item.bought == nil ? "I've bought it, just for me to see" : "You've bought it. Undo that", systemImage: "bag") {
                    model.update { vault in
                        vault.collections.change(match.item.id, in: match.collectionID) { $0.bought = $0.bought == nil ? BoughtMark(on: Date()) : nil }
                    }
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Surface.card, in: .rect(cornerRadius: 20))
        .onAppear { AccessibilityNotification.Announcement(words).post() }
    }

    /// What is left, for a round amount: the cheapest that would show something, until another is tapped.
    @ViewBuilder private var toFind: some View {
        let budgets = CollectionLookUp.budgets(in: collections)
        if let chosen = budget.flatMap({ budgets.contains($0) ? $0 : nil }) ?? budgets.first {
            VStack(alignment: .leading, spacing: 12) {
                Text("Still to find").font(.headline).accessibilityAddTraits(.isHeader)
                CollectionChips(choices: budgets, chosen: chosen, label: "For up to") { budget = $0 } title: { "Under \(GiftPrice.text($0))" }
                tiles(CollectionLookUp.under(chosen, in: collections))
            }
        }
    }

    private func grid(_ title: String, _ matches: [CollectionLookUp.Match]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            if matches.isEmpty { Text("Nothing with a price that low.").foregroundStyle(Brand.inkMuted) }
            tiles(matches)
        }
    }

    private func tiles(_ matches: [CollectionLookUp.Match]) -> some View {
        LazyVGrid(columns: typeSize.isAccessibilitySize ? [GridItem(.adaptive(minimum: 220), spacing: 10, alignment: .top)] : [GridItem(.adaptive(minimum: 104, maximum: 180), spacing: 10, alignment: .top)],
                  alignment: .leading, spacing: 16) {
            ForEach(matches) { match in
                NavigationLink { CollectionItemView(itemID: match.item.id, collectionID: match.collectionID) } label: {
                    CollectionTile(item: match.item, detail: price(match))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func price(_ match: CollectionLookUp.Match) -> String {
        [match.item.shortPrice(), match.item.state == .want ? "wanted" : nil,
         match.item.bought == nil ? nil : "bought by you", collections.count > 1 ? match.owner : nil].compactMap { $0 }.joined(separator: ", ")
    }

    private func place(_ match: CollectionLookUp.Match) -> String {
        [match.item.code?.value, match.item.spares > 0 ? "has \(match.item.spares + 1)" : nil, match.item.shortPrice(),
         collections.count > 1 ? "\(match.owner), \(match.collectionName)" : nil].compactMap { $0 }.joined(separator: ", ")
    }
}
