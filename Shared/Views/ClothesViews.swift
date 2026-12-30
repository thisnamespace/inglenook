import InglenookCore
import SwiftUI

// The children's clothes, in The house (30 Dec 2026): the sizes they are in, what they need, and what is put away for
// later. A size is only a size: no chart, no measure of a child, and no child beside another. For adults only.

/// The house's part about clothes. Draws nothing without a child in People, or on a child's own device.
struct ClothesSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let children = model.clothesChildren
        if !children.isEmpty {
            Section {
                ForEach(children) { child in
                    NavigationLink { ChildClothesView(childID: child.id) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(child.name)
                            Text(line(model.clothes.child(child.id))).font(.footnote).foregroundStyle(Brand.inkMuted)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                NavigationLink { StoredClothesView() } label: {
                    ValueRow("Put away for later", value: model.clothes.stored.isEmpty ? "Nothing" : "\(model.clothes.stored.count)")
                }
                Toggle("Say when the seasons change", isOn: Binding(
                    get: { model.clothes.saysSeasons },
                    set: { on in model.changeClothes { $0.saysSeasons = on } }))
            } header: {
                SectionHeader("Clothes")
            } footer: {
                FooterText("With that on, one line before a new term, cold weather and summer. Or just say \u{201C}\(children[0].name)'s pyjamas are too small\u{201D}.")
            }
            .lookRows()
        }
    }

    private func line(_ clothes: ChildClothes) -> String {
        let sizes = ClothesSays.summary(clothes) ?? "No sizes yet"
        return clothes.needed.isEmpty ? sizes : "\(sizes). Needs \(clothes.needed.count == 1 ? "1 thing" : "\(clothes.needed.count) things")"
    }
}

/// A size to note, over a child's page.
private struct SizeToNote: Identifiable {
    let id = UUID()
    /// Empty for something typed.
    var what: String
    var size: String
}

/// One child: sizes now, what they need, and what still fits.
struct ChildClothesView: View {
    @Environment(AppModel.self) private var model
    let childID: FamilyProfile.ID
    @State private var noting: SizeToNote?
    @State private var newThing = ""
    @State private var said: String?
    @State private var confirmingDelete = false

    var body: some View {
        if let child = model.clothesChildren.first(where: { $0.id == childID }) {
            form(child, model.clothes.child(childID))
        } else {
            Text("There's nothing here.").navigationTitle("Clothes")
        }
    }

    private func form(_ child: FamilyProfile, _ clothes: ChildClothes) -> some View {
        Form {
            ForEach(model.clothes.outgrown.filter { $0.child == childID }) { old in
                Section { GrownOutOfRows(old: old, child: child) }
                    .lookRows()
            }
            sizesSection(clothes)
            neededSection(child, clothes)
            Section {
                NavigationLink("What still fits?") { StillFitsView(child: child) }
            } footer: {
                TipText("A quick look by kind. No counting.")
            }
            .lookRows()
            Section {
                Toggle("Say when to look at their shoes", isOn: Binding(
                    get: { clothes.shoeWeeks != nil },
                    set: { on in setShoes(on ? 8 : nil) }))
                if let weeks = clothes.shoeWeeks {
                    Stepper(value: Binding(get: { weeks }, set: { setShoes($0) }), in: ChildClothes.weeksRange) { Text("Every \(weeks) weeks") }
                }
            }
            .lookRows()
            if clothes != ChildClothes.none(childID) {
                Section {
                    Button("Delete \(child.name)'s clothes", role: .destructive) { confirmingDelete = true }
                        .confirmationDialog("Delete what is kept about \(child.name)'s clothes?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                            Button("Delete", role: .destructive) { model.changeClothes { $0.forget(childID) } }
                        } message: {
                            Text("Sizes, what they need and the last look go. Anything put away stays, for whoever it fits.")
                        }
                }
                .lookRows()
            }
        }
        .pushedTitle(child.name)
        .sheet(item: $noting) { note in SizeForm(child: child, what: note.what, size: note.size).talksInFront() }
        .lookPage()
    }

    private func setShoes(_ weeks: Int?) {
        model.changeClothes { $0.checkShoes(everyWeeks: weeks, for: childID, now: Date(), calendar: .current) }
    }

    // MARK: Sizes

    private func sizesSection(_ clothes: ChildClothes) -> some View {
        let others = clothes.sizes.filter { !WornSize.usual.contains($0.what) }
        return Section {
            ForEach(WornSize.usual + others.map(\.what), id: \.self) { what in
                let worn = clothes.size(what)
                Button { noting = SizeToNote(what: what, size: worn?.size ?? "") } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(worn?.line ?? what).foregroundStyle(Color.primary)
                        Text(worn.flatMap { ClothesSays.noted($0, calendar: .current) } ?? "Add a size").font(.footnote).foregroundStyle(Brand.inkMuted)
                    }
                    .accessibilityElement(children: .combine)
                }
                .accessibilityHint("Change the size")
            }
            Button("Something else") { noting = SizeToNote(what: "", size: "") }
        } header: {
            SectionHeader("Sizes now")
        }
        .lookRows()
    }

    // MARK: Needed

    private func neededSection(_ child: FamilyProfile, _ clothes: ChildClothes) -> some View {
        Section {
            ForEach(clothes.needed) { thing in
                Menu {
                    Button("Bought") { model.changeClothes { $0.got(thing.id, for: childID) } }
                    Button("Add to the shopping list") {
                        said = model.addToShoppingList([thing.line]).isEmpty ? "\(thing.line): on the shopping list." : "It was on the list already."
                    }
                    Button("Make it a gift idea") { said = model.makeGift(of: thing, for: child) }
                    Button("A size up") { model.changeClothes { $0.sizeUp(thing.id, for: childID) } }
                    Button("Delete", role: .destructive) { model.changeClothes { $0.got(thing.id, for: childID) } }
                } label: {
                    Text(thing.line)
                        .foregroundStyle(Color.primary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityHint("Bought it, or where to put it")
            }
            AddRow("Something they need, such as pyjamas", text: $newThing, addLabel: "Add to what they need", wraps: true, fieldLabel: "Something they need") {
                let what = newThing.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !what.isEmpty else { return }
                model.changeClothes { $0.need(what, sizeUp: false, for: childID) }
                newThing = ""
            }
            if let said { NoticeRow(said, kind: .done) }
        } header: {
            SectionHeader("Needed")
        } footer: {
            TipText("Tap one to say it's bought, or to put it on the shopping list. The list has the size and no name.")
        }
        .lookRows()
    }
}

/// A size for something, typed, or one tap up.
struct SizeForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let child: FamilyProfile
    /// Empty when the person names it.
    let named: String
    @State private var what: String
    @State private var size: String

    init(child: FamilyProfile, what: String, size: String) {
        self.child = child
        named = what
        _what = State(initialValue: what)
        _size = State(initialValue: size)
    }

    private var isShoes: Bool { ClothesKind.of(what) == .shoes }

    /// Every box on the form, kept across a lock and put back (`KeptTyped`).
    private struct Typed: Codable, Equatable {
        var what: String
        var size: String
    }

    private var typed: Typed {
        get { Typed(what: what, size: size) }
        nonmutating set {
            what = newValue.what
            size = newValue.size
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if named.isEmpty {
                        TextField("Such as swimsuit", text: $what, axis: .vertical).accessibilityLabel("What it is")
                    }
                    TextField(isShoes ? "Such as 9" : "Such as age 4 to 5", text: $size, axis: .vertical)
                        .accessibilityLabel("Size")
                        .accessibilityIdentifier("clothes-size")
                    if let next = ClothesSays.next(after: size, what: what) {
                        Button("Up to \(ClothesSays.size(next, shoes: isShoes))") { save(next) }
                            .accessibilityIdentifier("clothes-size-up")
                    }
                } footer: {
                    FooterText("As it is on the label.")
                }
                .lookRows()
                if !named.isEmpty, model.clothes.child(child.id).size(named) != nil {
                    Section { Button("Take this size off", role: .destructive) { save("") } }
                        .lookRows()
                }
            }
            .lookPage()
            .navigationTitle(named.isEmpty ? "A size" : named)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(keeping: Binding(get: { typed }, set: { typed = $0 }), as: .size, of: named.isEmpty ? nil : named, within: child.id.uuidString) { $0.what }
            .saveButton(missing: WhatIsMissing.size(what: what, size: size)) { save(size) }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 320)
        #endif
    }

    private func save(_ size: String) {
        model.noteSize(size, what: what, for: child.id)
        dismiss()
    }
}

/// A look through by kind: fine, getting small, or need more.
struct StillFitsView: View {
    @Environment(AppModel.self) private var model
    let child: FamilyProfile

    var body: some View {
        let clothes = model.clothes.child(child.id)
        Form {
            Section {
                ForEach(ClothesKind.allCases) { kind in
                    Picker(kind.label, selection: Binding(
                        get: { clothes.fit(kind) },
                        set: { fit in model.changeClothes { $0.mark(kind, fit, for: child.id, now: Date(), calendar: .current) } })) {
                        Text("Not looked at").tag(nil as StillFits?)
                        ForEach(StillFits.allCases) { Text($0.label).tag(Optional($0)) }
                    }
                }
            } footer: {
                FooterText("Need more puts it on what \(child.name) needs, a size up if it was getting small.")
            }
            .lookRows()
        }
        .pushedTitle("What still fits?")
        .lookPage()
    }
}

// MARK: Put away for later

private struct StoredToChange: Identifiable {
    let id = UUID()
    var thing: StoredClothes?
}

/// Hand-me-downs and things bought ahead, with where they are.
struct StoredClothesView: View {
    @Environment(AppModel.self) private var model
    @State private var changing: StoredToChange?

    var body: some View {
        let stored = model.clothes.stored
        List {
            if stored.isEmpty {
                EmptyState(title: "Nothing put away", systemImage: "shippingbox", message: "Note a box of hand-me-downs, or something bought ahead, and where it is.")
            }
            Section {
                ForEach(stored) { thing in
                    Button { changing = StoredToChange(thing: thing) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title(thing)).foregroundStyle(Color.primary)
                            Text(thing.place.isEmpty ? "Say where it is" : thing.words).font(.footnote).foregroundStyle(Brand.inkMuted)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .onDelete { offsets in
                    let gone = offsets.compactMap { stored.indices.contains($0) ? stored[$0].id : nil }
                    model.changeClothes { book in gone.forEach { book.deleteStored($0) } }
                }
                Button("Add something", systemImage: "plus") { changing = StoredToChange(thing: nil) }
            } footer: {
                FooterText("When a child reaches the size, Home says so once.")
            }
            .lookRows()
        }
        .pushedTitle("Put away for later")
        .sheet(item: $changing) { StoredClothesForm(thing: $0.thing).talksInFront() }
        .lookPage()
    }

    private func title(_ thing: StoredClothes) -> String {
        let size = ClothesSays.size(thing.size, shoes: thing.isShoes)
        let words = size.prefix(1).uppercased() + size.dropFirst()
        return thing.forWhom.flatMap { model.vault.profiles.profile($0)?.name }.map { "\(words), for \($0)" } ?? words
    }
}

struct StoredClothesForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let thing: StoredClothes?
    @State private var what: String
    @State private var size: String
    @State private var isShoes: Bool
    @State private var forWhom: FamilyProfile.ID?
    @State private var place: String
    @State private var problem: String?

    init(thing: StoredClothes?) {
        self.thing = thing
        _what = State(initialValue: thing?.what ?? "")
        _size = State(initialValue: thing?.size ?? "")
        _isShoes = State(initialValue: thing?.isShoes ?? false)
        _forWhom = State(initialValue: thing?.forWhom)
        _place = State(initialValue: thing?.place ?? "")
    }

    /// Every box on the form, kept across a lock and put back (`KeptTyped`).
    private struct Typed: Codable, Equatable {
        var what: String
        var size: String
        var isShoes: Bool
        var forWhom: UUID?
        var place: String
    }

    private var typed: Typed {
        get { Typed(what: what, size: size, isShoes: isShoes, forWhom: forWhom, place: place) }
        nonmutating set {
            what = newValue.what
            size = newValue.size
            isShoes = newValue.isShoes
            forWhom = newValue.forWhom
            place = newValue.place
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(isShoes ? "Size, such as 9" : "Size, such as age 5 to 6", text: $size, axis: .vertical)
                        .accessibilityLabel("Size")
                        .accessibilityIdentifier("stored-size")
                    Toggle("It's shoes", isOn: $isShoes)
                    TextField("Where, such as box in the loft", text: $place, axis: .vertical).accessibilityLabel("Where it is")
                    TextField("What, if it isn't a mixture", text: $what, axis: .vertical).accessibilityLabel("What it is")
                    Picker("For", selection: $forWhom) {
                        Text("Whoever it fits").tag(nil as FamilyProfile.ID?)
                        ForEach(model.clothesChildren) { Text($0.name).tag(Optional($0.id)) }
                    }
                    if let problem { NoticeRow(problem, kind: .problem) }
                }
                .lookRows()
                if let thing {
                    Section {
                        Button("Delete", role: .destructive) {
                            model.changeClothes { $0.deleteStored(thing.id) }
                            dismiss()
                        }
                    }
                    .lookRows()
                }
            }
            .lookPage()
            .navigationTitle("Put away")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(keeping: Binding(get: { typed }, set: { typed = $0 }), as: .storedClothes, of: thing?.id.uuidString) { $0.what.isEmpty ? $0.size : $0.what }
            .saveButton(missing: nil, action: save)
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 420)
        #endif
    }

    private func save() {
        problem = model.changeClothes { try $0.keep(thing?.id, what: what, size: size, isShoes: isShoes, forWhom: forWhom, place: place) }
        if problem == nil { dismiss() }
    }
}

/// What to do with what a child has moved on from: keep it for a younger one, keep it for later, or pass it on.
struct GrownOutOfRows: View {
    @Environment(AppModel.self) private var model
    let old: GrownOutOf
    let child: FamilyProfile
    @State private var problem: String?

    var body: some View {
        let younger = ClothesBook.younger(than: child, in: model.vault.profiles)
        Text(ClothesSays.grownOutOf(old, name: child.name)).foregroundStyle(Color.primary)
        Button(younger.map { "Keep for \($0.name)" } ?? "Keep for later") { model.changeClothes { $0.keep(old, for: younger?.id) } }
        if model.canWriteReminders {
            Button("Pass on or sell") { problem = model.passOn(old) }
                .accessibilityHint("Adds it to Reminders, with no name")
        }
        Button("Nothing to do") { model.changeClothes { $0.dealtWith(old) } }
        if let problem { NoticeRow(problem, kind: .problem) }
    }
}

/// The one line about clothes on home's card, on a day with nothing else about the house to say.
struct ClothesCardRows: View {
    @Environment(AppModel.self) private var model
    let line: ClothesLine

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch line {
            case .putAway(let thing, let child):
                text(ClothesSays.waiting(thing, for: child.name))
                Button("OK") { model.changeClothes { $0.saidWaiting(thing.id, for: child.id) } }
                    .accessibilityLabel("OK, clothes put away")
            case .grownOutOf(let old, let child, _):
                GrownOutOfRows(old: old, child: child)
            case .shoes(let children):
                text(ClothesSays.shoes(children.map(\.name)))
                Button("They fit") { model.changeClothes { $0.shoesFit(children.map(\.id), now: Date(), calendar: .current) } }
                ForEach(children) { child in
                    Button("\(child.name)'s are too small") { model.changeClothes { $0.need(WornSize.shoes, sizeUp: true, for: child.id) } }
                }
            case .season(let season, let key):
                text(season.words)
                Button("OK") { model.changeClothes { $0.putAwaySeason(key) } }
                    .accessibilityLabel("OK, a look through")
            }
        }
        .buttonStyle(.bordered)
    }

    private func text(_ words: String) -> some View {
        Text(words).foregroundStyle(Color.primary).fixedSize(horizontal: false, vertical: true)
    }
}

/// Juno's page, or the look through, for a shot.
struct FirstClothesScreen: View {
    @Environment(AppModel.self) private var model
    var look = false

    var body: some View {
        if let child = model.clothesChildren.first(where: { $0.name == "Juno" }) ?? model.clothesChildren.first {
            if look { StillFitsView(child: child) } else { ChildClothesView(childID: child.id) }
        }
    }
}
