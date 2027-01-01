import InglenookCore
import SwiftUI

// Keeping your place across a lock (Michael's decision, 23 Dec 2026). See `KeptPlace`.

/// After a lock, opens a screen with something unsaved in it again, as you left it, on the pages of the tab it was on, so
/// Back and its title are as they were. With nothing unsaved a lock leads to Home's day and nothing opens (Michael,
/// 30 Dec 2026), but for the shopping list, for two hours, and the guide that sends you to Shortcuts.
private struct ReopensKeptPlace: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.ownTab) private var ownTab
    let isOn: Bool
    /// A page is pushed once the one under it is on show, as Family does with what it is asked for.
    @State private var isReady = false
    /// The screen last reopened, held so it stays on show as it slides away when you go back.
    @State private var shown: ReopenedScreen?

    /// Each tab has its own pages, and only one of them opens it. A window with no tabs, such as Settings on a Mac, never does.
    private var isHere: Bool { isOn && ownTab == model.reopenTab }

    func body(content: Content) -> some View {
        content.navigationDestination(isPresented: Binding(
            get: { isReady && isHere && model.reopenScreen != nil },
            set: { if !$0, isHere { model.reopenScreen = nil } })) {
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
            case .appleSharing:
                AppleSharingView()
            case nil:
                EmptyView()
            }
        }
        .onChange(of: model.reopenScreen, initial: true) { _, screen in
            if let screen, isHere { shown = screen }
        }
        .onAppear {
            isReady = true
            if let ownTab { model.placeKeeper.leaveShopping(on: ownTab) }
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

/// Goes to the tab of what was put back after a lock, once, and only from Home, where a lock leads: someone who has gone
/// elsewhere stays there. It waits for a sheet asked for from outside, which is over Home.
private struct GoesToReopened: ViewModifier {
    @Environment(AppModel.self) private var model
    let window: WindowTab

    private var tab: AppTab? { model.sheetTurns.front == .asked ? nil : model.tabToShow }

    func body(content: Content) -> some View {
        content.onChange(of: tab, initial: true) { _, tab in
            guard let tab else { return }
            model.tabToShow = nil
            if window.selected == .today { window.show(tab) }
        }
    }
}

extension EnvironmentValues {
    /// The tab a page, or a sheet over it, is on. Nil over all of them, and in a window with none.
    @Entry var ownTab: AppTab?
    /// True on a form opened from an email: its words are someone else's, so a lock drops it rather than
    /// put them in the vault (rule 6). The date is found again when Inglenook next looks.
    @Entry var keepsNoPlace = false
}

/// Joins the screen to the ones a lock keeps the place of, while it is on show.
private struct KeepsPlaceOnLock: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.keepsNoPlace) private var keepsNoPlace
    @Environment(\.ownTab) private var ownTab
    @State private var id = UUID()
    let isMoney: Bool
    let write: PlaceKeeper.Write

    func body(content: Content) -> some View {
        content
            .onAppear { if !keepsNoPlace { model.placeKeeper.join(id, isMoney: isMoney, tab: ownTab, write) } }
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
    /// Opens a screen with something unsaved in it again after a lock. On the first page of every tab, inside its
    /// navigation stack: the tab it was on opens it.
    /// - Parameter isOn: false while the tab was asked to open something else.
    func reopensKeptPlace(_ isOn: Bool = true) -> some View {
        modifier(ReopensKeptPlace(isOn: isOn))
    }

    /// Opens the form you were filling in again after a lock, over the tab it was on.
    func reopensKeptForm(in window: WindowTab) -> some View {
        modifier(ReopensKeptForm()).modifier(GoesToReopened(window: window))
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
