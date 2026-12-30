import InglenookCore
import SwiftUI

// Keeping your place across a lock (Michael's decision, 23 Dec 2026). See `KeptPlace`.

/// After a lock, opens a screen with something unsaved in it again, over Home's day, as you left it. With
/// nothing unsaved a lock leads to the day and nothing opens (Michael, 30 Dec 2026), but for the shopping list, for two
/// hours, and the guide that sends you to Shortcuts.
private struct ReopensKeptPlace: ViewModifier {
    @Environment(AppModel.self) private var model
    /// The screen last reopened, held so it stays on show as it slides away when you go back.
    @State private var shown: ReopenedScreen?

    func body(content: Content) -> some View {
        content.navigationDestination(isPresented: Binding(
            get: { model.reopenScreen != nil },
            set: { if !$0 { model.reopenScreen = nil } })) {
            switch model.reopenScreen ?? shown {
            case .cleanUp:
                PhotoCleanupView(resuming: true)
            case .mealWeek(let place):
                MealWeekView(resuming: place)
            case .recipe(let recipe):
                RecipeEditor(recipeID: recipe.recipeID, resuming: recipe)
            case .shopping:
                GroceryListView()
            case .emailGuide:
                EmailsThatMatterView()
            case nil:
                EmptyView()
            }
        }
        .onChange(of: model.reopenScreen, initial: true) { _, screen in
            if let screen { shown = screen }
        }
    }
}

/// After a lock, opens the form you were filling in again as a sheet, as you left it. Where a control or the share sheet
/// has opened something already, it waits for that to close (`SheetTurns`).
private struct ReopensKeptForm: ViewModifier {
    @Environment(AppModel.self) private var model

    private var isInFront: Bool { model.sheetTurns.front == .kept }
    private var isWaiting: Bool { (model.reopenSheet != nil || model.reopenCapture != nil) && model.sheetTurns.front == nil }

    private func hasClosed() {
        if model.reopenSheet == nil, model.reopenCapture == nil { model.sheetTurns.closed(.kept) }
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: isWaiting, initial: true) { _, waits in if waits { model.sheetTurns.take(.kept) } }
            .sheet(item: Binding(get: { isInFront ? model.reopenSheet : nil }, set: { model.reopenSheet = $0 }), onDismiss: { hasClosed() }) { sheet in
                Group {
                    switch sheet.form {
                    case .event(let event):
                        EventEditorView(kept: event)
                    case .reminder(let reminder):
                        ReminderEditorView(kept: reminder)
                    case .book(let book):
                        BookForm(kept: book, found: model.awayMatches(for: book.book.id))
                    case .typed(let typed):
                        KeptFormView(kept: typed)
                    case .recipe:
                        // Reopened as a screen on its tab instead.
                        EmptyView()
                    }
                }
                .talksInFront()
            }
            // Capture with its drafts (Michael's decision, 26 Dec 2026). Never at the same time as
            // the sheet above: a form open over Capture comes back inside it.
            .sheet(item: Binding(get: { isInFront ? model.reopenCapture : nil }, set: { model.reopenCapture = $0 }), onDismiss: { hasClosed() }) { reopened in
                CaptureView(resuming: reopened).talksInFront()
            }
    }
}

extension EnvironmentValues {
    /// True on a form opened from an email: its words are someone else's, so a lock drops it rather than
    /// put them in the vault (rule 6). The date is found again when Inglenook next looks.
    @Entry var keepsNoPlace = false
}

/// Joins the screen to the ones a lock keeps the place of, while it is on show.
private struct KeepsPlaceOnLock: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.keepsNoPlace) private var keepsNoPlace
    @State private var id = UUID()
    let isMoney: Bool
    let write: PlaceKeeper.Write

    func body(content: Content) -> some View {
        content
            .onAppear { if !keepsNoPlace { model.placeKeeper.join(id, isMoney: isMoney, write) } }
            // Going while locked is the lock itself, which has already read the place.
            .onDisappear {
                guard model.state == .unlocked else { return }
                model.placeKeeper.leave(id)
                // Saved or let go, so what was sealed as money locked under it is done with.
                if isMoney { model.dropKeptMoneyForm() }
            }
    }
}

extension View {
    /// Opens a screen with something unsaved in it again after a lock. On Home, where a lock leads.
    func reopensKeptPlace() -> some View {
        modifier(ReopensKeptPlace())
    }

    /// Opens the form you were filling in again after a lock, over every tab.
    func reopensKeptForm() -> some View {
        modifier(ReopensKeptForm())
    }

    /// As Inglenook locks while this screen is on show, `write` puts its place into the kept place. It
    /// writes nothing while nothing is unsaved, so that the screen doesn't come back for no reason.
    /// It reads the screen's state as it is at that moment, so it should read `@State` and bindings,
    /// not values copied when the screen appeared.
    /// - Parameter isMoney: it may hold an amount, so with the money lock on it is kept behind that lock.
    func keepsPlaceOnLock(isMoney: Bool = false, _ write: @escaping PlaceKeeper.Write) -> some View {
        modifier(KeepsPlaceOnLock(isMoney: isMoney, write: write))
    }
}
