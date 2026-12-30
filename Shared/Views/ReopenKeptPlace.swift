import InglenookCore
import SwiftUI

// Keeping your place across a lock (Michael's decision, 23 Dec 2026). See `KeptPlace`.

/// After a lock, opens a screen with something unsaved in it again, over Home's day, as you left it. With
/// nothing unsaved a lock leads to the day and nothing opens (Michael, 30 Dec 2026).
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
            case nil:
                EmptyView()
            }
        }
        .onChange(of: model.reopenScreen, initial: true) { _, screen in
            if let screen { shown = screen }
        }
    }
}

/// After a lock, opens the form you were filling in again as a sheet, as you left it.
private struct ReopensKeptForm: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .sheet(item: Bindable(model).reopenSheet) { sheet in
                Group {
                    switch sheet.form {
                    case .event(let event):
                        EventEditorView(kept: event)
                    case .reminder(let reminder):
                        ReminderEditorView(kept: reminder)
                    case .book(let book):
                        BookForm(kept: book)
                    case .recipe:
                        // Reopened as a screen on its tab instead.
                        EmptyView()
                    }
                }
                .talksInFront()
            }
            // Capture with its drafts (Michael's decision, 26 Dec 2026). Never at the same time as
            // the sheet above: a form open over Capture comes back inside it.
            .sheet(item: Bindable(model).reopenCapture) { reopened in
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
    let write: PlaceKeeper.Write

    func body(content: Content) -> some View {
        content
            .onAppear { if !keepsNoPlace { model.placeKeeper.join(id, write) } }
            // Going while locked is the lock itself, which has already read the place.
            .onDisappear { if model.state == .unlocked { model.placeKeeper.leave(id) } }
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
    func keepsPlaceOnLock(_ write: @escaping PlaceKeeper.Write) -> some View {
        modifier(KeepsPlaceOnLock(write: write))
    }
}
