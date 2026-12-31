import InglenookCore
import PhotosUI
import SwiftUI
#if os(iOS)
import VisionKit
#endif

// Recipes from cookery books (asked for by Michael, 30 Dec 2026: "I want to be able to give it photos from my favourite
// books"). Up to ten pages at once, read on this device. The ones that look right are saved on one tap and the
// doubtful ones are opened in the recipe form. The pictures are never kept or sent.

/// What the recipe form starts with, when something was read or named already.
struct RecipePrefill {
    var title: String
    var serves = 4
    var minutes: Int?
    var ingredients: [String] = []
    var steps: [String] = []
    /// The cookery book and page. Nil for a recipe someone is typing.
    var book: String?
    var doubts: [String] = []
    /// The lines that were hard to read, as they were read.
    var unsure: [String] = []

    init(title: String) { self.title = title }

    init(_ read: ReadRecipe, from book: String) {
        title = read.title
        serves = read.serves ?? 4
        minutes = read.minutes
        ingredients = read.ingredients.map(\.text)
        steps = read.steps.map(\.text)
        self.book = ReadRecipe.source(book: book, page: read.page) ?? ""
        doubts = read.doubts
        unsure = read.unsureLines
    }

    /// Whether an ingredient, as the form shows it, came from a line that was hard to read.
    func isUnsure(_ line: String) -> Bool {
        unsure.contains { $0 == line || IngredientParser.ingredient(from: $0)?.line == line }
    }
}

/// At the top of the form for a recipe that was read: what to look at, with each doubtful line in full.
struct RecipeDoubtsSection: View {
    let prefill: RecipePrefill

    var body: some View {
        Section {
            ForEach(prefill.doubts, id: \.self) { NoticeRow($0, kind: .warning) }
            ForEach(Array(prefill.unsure.enumerated()), id: \.offset) { NoticeRow("Check: \($0.element)", kind: .note) }
        } header: {
            SectionHeader("Check against the book")
        }
        .lookRows()
    }
}

/// On a saved recipe: whether it is a favourite.
struct RecipeFavouriteSection: View {
    @Environment(AppModel.self) private var model
    let recipe: Recipe.ID

    var body: some View {
        Section {
            Toggle("A favourite", isOn: Binding(get: { model.meals.isFavourite(recipe) },
                                                set: { on in model.setMeals { $0.setFavourite(recipe, on) } }))
                .accessibilityIdentifier("recipe-favourite")
        } footer: {
            TipText("\u{201C}What shall we eat?\u{201D} puts favourites first.")
        }
        .lookRows()
    }
}

/// "Read from a cookery book", in Recipes.
struct RecipePagesButton: View {
    @Environment(AppModel.self) private var model
    @State private var reading = false

    var body: some View {
        Button("Read from a cookery book") { reading = true }
            .accessibilityHint("Takes or chooses photos of the pages")
            .accessibilityIdentifier("recipe-pages")
            // However it is put away, what was read goes.
            .sheet(isPresented: $reading, onDismiss: { model.recipePages.clear() }) {
                RecipePagesSheet().environment(model).talksInFront()
            }
            #if DEBUG
            .task { if EatSeed.hasPages, model.recipePages.isEmpty { reading = true } }
            #endif
    }
}

struct RecipePagesSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var chosen: [PhotosPickerItem] = []
    @State private var scanning = false
    @State private var leaving = false
    @State private var checking: ReadRecipe?

    var body: some View {
        let session = model.recipePages
        NavigationStack {
            Form {
                takeSection
                if session.reading != nil || session.note != nil || !session.problems.isEmpty { progressSection }
                if !session.sure.isEmpty { sureSection }
                if !session.doubtful.isEmpty {
                    Section {
                        ForEach(session.doubtful) { ReadRecipeRow(recipe: $0, open: open) }
                    } header: {
                        SectionHeader("Check these")
                    } footer: {
                        FooterText("Open one to put it right beside the book, then save it.")
                    }
                    .lookRows()
                }
            }
            .lookPage()
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle("From a cookery book")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            // Leaving would drop recipes not saved yet, so it asks.
            .wayOut(.close, holdsSwipe: !session.recipes.isEmpty) {
                if session.recipes.isEmpty { dismiss() } else { leaving = true }
            }
            .alert(session.recipes.count == 1 ? "Save 1 recipe?" : "Save \(session.recipes.count) recipes?", isPresented: $leaving) {
                let sure = session.sure
                if !sure.isEmpty {
                    Button(sure.count == session.recipes.count ? "Save" : "Save the \(sure.count) that look right") {
                        model.saveReadRecipes(sure)
                        dismiss()
                    }
                }
                Button("Keep looking", role: .cancel) {}
                Button("Don't save", role: .destructive) { dismiss() }
            } message: {
                Text("What isn't saved goes. The pictures aren't kept.")
            }
            .navigationDestination(item: $checking) { read in
                RecipeEditor(recipeID: nil, prefill: RecipePrefill(read, from: session.book)) { saved in
                    session.noteSaved([(read: read.id, saved: saved)], model.meals)
                }
            }
        }
        .onChange(of: chosen) { _, picked in
            guard !picked.isEmpty else { return }
            chosen = []
            Task {
                var photos: [Data] = []
                for item in picked { if let photo = try? await item.loadTransferable(type: Data.self) { photos.append(photo) } }
                if photos.isEmpty { session.say("Inglenook couldn't open those pictures. Try others.") }
                model.readRecipePages(photos)
            }
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $scanning) {
            Group {
                if PageScanner.canScan {
                    PageScanner { photos in
                        scanning = false
                        model.readRecipePages(photos)
                    }
                } else {
                    PhotoTaker { photo in
                        scanning = false
                        if let photo { model.readRecipePages([photo]) }
                    }
                }
            }
            .ignoresSafeArea()
        }
        #else
        .frame(minWidth: 480, minHeight: 560)
        #endif
        #if DEBUG
        .task { if EatSeed.hasPages, session.isEmpty { session.hold(EatSeed.pages, beside: model.meals) } }
        #endif
    }

    private var takeSection: some View {
        let session = model.recipePages, known = model.meals.cookeryBooks.prefix(3)
        let choose = session.isEmpty ? "Choose photos" : "Choose more photos", isLarge = typeSize.isAccessibilitySize
        return Section {
            if session.pages.room > 0 {
                #if os(iOS)
                if PageScanner.canScan || PhotoTaker.canTake {
                    Button(session.isEmpty ? "Photograph the pages" : "Photograph more pages", systemImage: "doc.viewfinder") { scanning = true }
                        .disabled(session.reading != nil)
                }
                #endif
                PhotosPicker(selection: $chosen, maxSelectionCount: session.pages.room, matching: .images) {
                    // Words only at the largest text sizes, where the symbol takes the room they need.
                    if isLarge { Text(choose).fixedSize(horizontal: false, vertical: true) } else { Label(choose, systemImage: "photo.on.rectangle") }
                }
                .disabled(session.reading != nil)
            }
            // Short, so it isn't cut off at the largest text sizes: the footer says it can be left out.
            TextField("Book name", text: Binding(get: { session.book }, set: { session.book = $0 }))
            if session.book.isEmpty {
                ForEach(Array(known), id: \.self) { name in Button(name) { session.book = name }.accessibilityHint("Uses this book's name") }
            }
        } footer: {
            FooterText("Up to \(RecipePages.most) pages at a time, read on this device. The pictures are never kept or sent. You can leave the book's name out.")
        }
        .lookRows()
    }

    private var progressSection: some View {
        let session = model.recipePages
        return Section {
            if let reading = session.reading { ProgressView(reading) }
            if let note = session.note { NoticeRow(note, kind: session.saved.isEmpty ? .note : .done) }
            if !session.saved.isEmpty { Button("Undo") { model.undoSavedRecipes() }.accessibilityHint("Takes them out of your recipes again") }
            ForEach(session.problems, id: \.self) { NoticeRow($0, kind: .warning) }
        }
        .lookRows()
    }

    private var sureSection: some View {
        let sure = model.recipePages.sure
        return Section {
            Button(sure.count == 1 ? "Save it" : "Save all \(sure.count) that look right") { model.saveReadRecipes(sure) }
                .disabled(model.recipePages.reading != nil)
                .accessibilityIdentifier("recipe-pages-save-all")
            ForEach(sure) { ReadRecipeRow(recipe: $0, open: open) }
        } header: {
            SectionHeader("These look right")
        } footer: {
            FooterText("Nothing is saved until you tap. Read each packet's label for allergies, as with any recipe.")
        }
        .lookRows()
    }

    private func open(_ recipe: ReadRecipe) { checking = recipe }
}

/// One recipe as it was read, to open, join to the one before, split, or leave out.
private struct ReadRecipeRow: View {
    @Environment(AppModel.self) private var model
    let recipe: ReadRecipe
    let open: (ReadRecipe) -> Void

    var body: some View {
        let session = model.recipePages
        Button { open(recipe) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(recipe.title.isEmpty ? "No name yet" : recipe.title).font(.headline).foregroundStyle(Color.primary)
                Text(summary).font(.footnote).foregroundStyle(Brand.inkMuted)
                ForEach(recipe.doubts, id: \.self) { Text($0).font(.footnote).foregroundStyle(Brand.emberInk) }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .accessibilityHint("Opens it to check")
        .accessibilityIdentifier("read-recipe-\(recipe.id)")
        if recipe.photos.count > 1 {
            Button("These are separate recipes") { session.split(recipe.id, model.meals) }
                .accessibilityLabel("Split \(recipe.title) into separate recipes")
        } else if session.pages.canJoin(recipe.id), !recipe.looksRight {
            Button("It's part of the one before") { session.join(recipe.id, model.meals) }
                .accessibilityLabel("Join \(recipe.title.isEmpty ? "this page" : recipe.title) to the recipe before it")
        }
        if !recipe.looksRight {
            Button("Leave it out") { session.leaveOut(recipe.id, model.meals) }
                .accessibilityLabel("Leave out \(recipe.title.isEmpty ? "this page" : recipe.title)")
        }
    }

    /// "Pages 1 and 2, 8 ingredients, 4 steps".
    private var summary: String {
        let pages = recipe.photos.count == 1 ? "Photo \(recipe.photos[0])" : "Photos \(recipe.photos.map(String.init).formatted(.list(type: .and)))"
        let ingredients = recipe.ingredients.count == 1 ? "1 ingredient" : "\(recipe.ingredients.count) ingredients"
        return "\(pages), \(ingredients), \(recipe.steps.count == 1 ? "1 step" : "\(recipe.steps.count) steps")"
    }
}

#if os(iOS)
/// The system's document camera, which finds the edges of each page and flattens it. It gives pictures and no words, and
/// they are let go once read.
struct PageScanner: UIViewControllerRepresentable {
    /// Empty when it was cancelled.
    let done: ([Data]) -> Void

    @MainActor static var canScan: Bool { VNDocumentCameraViewController.isSupported }

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ camera: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let done: ([Data]) -> Void

        init(done: @escaping ([Data]) -> Void) { self.done = done }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            // One more than there is room for, so that it can be said that some were left out.
            done((0..<min(scan.pageCount, RecipePages.most + 1)).compactMap { scan.imageOfPage(at: $0).jpegData(compressionQuality: 0.9) })
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { done([]) }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { done([]) }
    }
}
#endif
