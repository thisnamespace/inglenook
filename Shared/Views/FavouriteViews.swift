import InglenookCore
import SwiftUI

// The family's favourite dinners (asked for by Michael, 30 Dec 2026): the list, when each was last had, and bringing in
// a list from a notes app. A favourite may be only a name. All of it is changed and deleted here (rule 6).

/// Settings, Meals, Favourites, and the same from Meals and "What shall we eat?".
struct FavouritesView: View {
    @Environment(AppModel.self) private var model
    @State private var typed = ""
    @State private var pasting = false
    @State private var naming: FavouriteDish?
    @State private var message: String?
    @State private var added: [FavouriteDish.ID] = []

    static func count(_ favourites: Int) -> String {
        favourites == 0 ? "None" : favourites == 1 ? "1 dinner" : "\(favourites) dinners"
    }

    var body: some View {
        let rows = model.meals.favouriteRows(now: Date(), calendar: .current)
        Form {
            Section {
                AddRow("Such as fish pie", text: $typed, addLabel: "Add this favourite", wraps: true, fieldLabel: "A dinner you like", add: add)
                Button("Paste a list") { pasting = true }
                    .accessibilityHint("Brings in a list from a notes app, one dinner a line")
                    .accessibilityIdentifier("favourites-paste")
            } footer: {
                TipText("A name is enough. What it needs is asked when you pick it.")
            }
            .lookRows()

            if rows.isEmpty {
                Section {
                    EmptyState(title: "No favourites yet", systemImage: "heart",
                               message: "Add the dinners you come back to, and \u{201C}What shall we eat?\u{201D} chooses from them.")
                }
                .lookRows()
            } else {
                Section {
                    ForEach(rows) { row in
                        if let recipe = row.favourite.recipeID {
                            NavigationLink { RecipeEditor(recipeID: recipe) } label: { FavouriteRowLabel(row: row) }
                        } else {
                            Button { naming = row.favourite } label: { FavouriteRowLabel(row: row) }
                        }
                    }
                    .onDelete { offsets in
                        let going = offsets.compactMap { rows.indices.contains($0) ? rows[$0].id : nil }
                        model.setMeals { $0.removeFavourites(going) }
                    }
                } header: {
                    SectionHeader("Longest since first")
                } footer: {
                    FooterText("Worked out from the meals you have planned here. Swipe one to take it off. Its recipe stays.")
                }
                .lookRows()
            }
        }
        .pushedTitle("Favourites")
        .scrollDismissesKeyboard(.immediately)
        .lookPage()
        .resultBanner($message, undo: added.isEmpty ? nil : {
            let going = added
            added = []
            message = nil
            model.setMeals { $0.removeFavourites(going) }
        })
        .sheet(isPresented: $pasting) {
            DishListSheet { ids in
                added = ids
                message = ids.isEmpty ? nil : "Added \(Self.count(ids.count))"
            }
            .environment(model)
            .talksInFront()
        }
        .sheet(item: $naming) { favourite in
            FavouriteEditor(favourite: favourite).environment(model).talksInFront()
        }
    }

    private func add() {
        let title = typed
        var new: FavouriteDish?
        model.setMeals { new = $0.addFavourite(title) }
        added = []
        if new != nil { typed = "" } else { message = "That one is there already" }
    }
}

private struct FavouriteRowLabel: View {
    let row: FavouriteRow

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(row.favourite.title).foregroundStyle(Color.primary)
            ForEach([row.line, row.favourite.recipeID == nil ? "Only a name so far" : nil, row.favourite.note].compactMap { $0 }, id: \.self) {
                Text($0).font(.footnote).foregroundStyle(Brand.inkMuted)
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// A favourite that is only a name: put right, given its recipe, or taken off.
private struct FavouriteEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let favourite: FavouriteDish
    @State private var title: String

    init(favourite: FavouriteDish) {
        self.favourite = favourite
        _title = State(initialValue: favourite.title)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $title, axis: .vertical).accessibilityLabel("Dinner's name")
                }
                .lookRows()
                Section {
                    NavigationLink("Add its recipe") { RecipeEditor(recipeID: nil, prefill: RecipePrefill(title: favourite.title)) }
                } footer: {
                    FooterText("With a recipe, its shopping goes on the list and its ingredients are checked for allergies.")
                }
                .lookRows()
                Section {
                    Button("Take off the favourites", role: .destructive) {
                        model.setMeals { $0.removeFavourites([favourite.id]) }
                        dismiss()
                    }
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle("Favourite")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        model.setMeals { $0.renameFavourite(favourite.id, to: title) }
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        // Its recipe was saved, so this is done.
        .onChange(of: model.meals.favourites) { _, all in
            if all.first(where: { $0.id == favourite.id })?.recipeID != nil { dismiss() }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 320)
        #endif
    }
}

/// A list pasted from a notes app, or shared to Capture: a table to look over, then one tap. Nothing is kept until then.
struct DishListSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// Told which were added.
    let done: ([FavouriteDish.ID]) -> Void
    @State private var text: String
    @State private var lines: [DishLine] = []
    @ScaledMetric(relativeTo: .body) private var boxHeight: CGFloat = 140

    init(text: String = "", done: @escaping ([FavouriteDish.ID]) -> Void) {
        self.done = done
        _text = State(initialValue: text)
    }

    private var chosen: Int { lines.filter { $0.isTicked && $0.canBeTicked }.count }

    var body: some View {
        NavigationStack {
            Form {
                if lines.isEmpty {
                    Section {
                        PasteButton(payloadType: String.self) { strings in
                            let pasted = strings.joined(separator: "\n")
                            Task { @MainActor in text = pasted }
                        }
                        .buttonBorderShape(.capsule)
                        TextEditor(text: $text)
                            .frame(minHeight: boxHeight)
                            .accessibilityLabel("Your list, one dinner on each line")
                    } footer: {
                        FooterText("One dinner a line. Bullets, ticks, headings and days are left out. You check it before anything is added.")
                    }
                    .lookRows()
                } else {
                    Section {
                        ForEach($lines) { $line in
                            Toggle(isOn: $line.isTicked) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(line.title)
                                    ForEach([line.status, line.note].compactMap { $0 }, id: \.self) {
                                        Text($0).font(.footnote).foregroundStyle(Brand.inkMuted)
                                    }
                                }
                                .fixedSize(horizontal: false, vertical: true)
                            }
                            .disabled(!line.canBeTicked)
                        }
                    } header: {
                        SectionHeader(lines.count == 1 ? "1 line read" : "\(lines.count) lines read")
                    } footer: {
                        FooterText("Switch off anything that isn't a dinner.")
                    }
                    .lookRows()
                    Section {
                        Button("Change the list") { lines = [] }
                    }
                    .lookRows()
                }
            }
            .lookPage()
            .navigationTitle("Paste a list")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if !lines.isEmpty {
                        Button("Add \(chosen)", action: add)
                            .disabled(chosen == 0)
                            .accessibilityLabel("Add \(FavouritesView.count(chosen))")
                            .accessibilityIdentifier("dish-list-add")
                    }
                }
            }
        }
        // Read as it arrives, but not while it is being typed.
        .onChange(of: text, initial: true) { old, new in
            if new.count > old.count + 20 || old == new { read() }
        }
        .safeAreaInset(edge: .bottom) {
            if lines.isEmpty, text.contains(where: \.isLetter) {
                Button("Read it") { read() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding()
                    .accessibilityIdentifier("dish-list-read")
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
        #endif
    }

    private func read() { lines = DishListReader.read(text, in: model.meals) }

    private func add() {
        var ids: [FavouriteDish.ID] = []
        let chosen = lines
        model.setMeals { ids = $0.addFavourites(chosen) }
        done(ids)
        dismiss()
    }
}

/// In Capture, when what was shared or pasted reads as a list of dinners. It has no dates, so there is nothing else to do with it.
struct DishListFoundSection: View {
    @Environment(AppModel.self) private var model
    let text: String
    @State private var reading = false
    @State private var added: Int?

    var body: some View {
        if let added {
            Section { NoticeRow("Added \(FavouritesView.count(added)) to your favourites", kind: .done) }
                .lookRows()
        } else if DishListReader.looksLikeAList(text) {
            Section {
                Text("Is this a list of dinners?")
                Button("Add them to your favourites") { reading = true }
                    .accessibilityIdentifier("capture-dish-list")
                    .sheet(isPresented: $reading) {
                        DishListSheet(text: text) { added = $0.isEmpty ? nil : $0.count }.environment(model).talksInFront()
                    }
            } footer: {
                FooterText("You check the list first. \u{201C}What shall we eat?\u{201D} chooses from them.")
            }
            .lookRows()
        }
    }
}
