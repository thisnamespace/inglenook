import InglenookCore
import SwiftUI

// A form keeps what was typed when Inglenook locks part-way through it (Michael's decision, 30 Dec 2026). It is
// asked for with the form's way out, since both turn on the same thing: whether anything has been changed.
// What is kept is `KeptTyped`, in the vault only, and `KeptFormView` opens the form on it again after Face ID.

extension EnvironmentValues {
    /// What was typed before the lock, for the form it is put back into.
    @Entry var keptForm: KeptTyped?
}

private struct KeepsTyped<Typed: Codable & Equatable>: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.keptForm) private var before
    /// Every box on the form, read as it is now and written when it is put back.
    @Binding var typed: Typed
    let kind: KeptTyped.Kind
    let id: String?
    let within: String?
    let onAPage: Bool
    let mayKeep: Bool
    let isDone: Bool
    let withoutAmounts: ((Typed) -> Typed?)?
    let title: (Typed) -> String
    @State private var opened: Typed?
    @State private var hasSettled = false
    /// Put back after a lock, so it holds something unsaved whatever is in it now.
    @State private var isBack = false
    /// `isDone` as it is now: what is read at a lock was set up as the form appeared.
    @State private var isOver = false

    private var hasChanges: Bool { !isDone && (isBack || (hasSettled && opened != typed)) }

    func body(content: Content) -> some View {
        content
            // Put back, it is a sheet, whatever it was before.
            .wayOut(isDone ? .close : onAPage && !isBack ? .page(hasChanges: hasChanges) : .cancel(hasChanges: hasChanges))
            .onChange(of: typed, initial: true) { _, now in if !hasSettled { opened = now } }
            .onChange(of: isDone, initial: true) { _, done in isOver = done }
            .task {
                guard !hasSettled else { return }
                if let before, before.kind == kind, let fields = before.read(Typed.self) {
                    typed = fields
                    isBack = true
                } else {
                    // The first moment is left for what a form fills in by itself.
                    try? await Task.sleep(for: .milliseconds(300))
                }
                hasSettled = true
            }
            .keepsPlaceOnLock(isMoney: kind.isMoney) { place in
                if hasChanges, mayKeep, !isOver, let form = kept { place.form = .typed(form) }
            }
    }

    /// With the money lock on, an amount goes only behind it: never into the vault, even when it couldn't be sealed.
    private var kept: KeptTyped? {
        let isBare = kind.losesAmounts(lockIsOn: model.moneyLockIsOn, isOpen: !model.moneyIsLocked, intoVault: model.placeKeeper.isPacking)
        guard let fields = isBare ? withoutAmounts?(typed) : typed else { return nil }
        return KeptTyped(kind, id: id, within: within, title: title(fields), fields: fields)
    }
}

extension View {
    /// Cancel on a form, which asks once anything in it has been changed, and keeps it across a lock.
    /// - Parameters:
    ///   - typed: every box on it.
    ///   - id: the thing being changed. Nil for a new one.
    ///   - within: what it is part of, where that isn't in the boxes.
    ///   - onAPage: it is pushed and not a sheet, so it has iOS's own Back until something is changed.
    ///   - mayKeep: false for words someone else wrote, or for what goes with the screen it was opened from.
    ///   - isDone: it has been sent or kept, and only says so now: there is nothing left to lose.
    ///   - title: its name or first words, for What Inglenook knows.
    ///   - withoutAmounts: for a money form, the same with no amount in it, or nil when nothing would be left.
    func wayOut<Typed: Codable & Equatable>(keeping typed: Binding<Typed>, as kind: KeptTyped.Kind, of id: String? = nil, within: String? = nil,
                                            onAPage: Bool = false, mayKeep: Bool = true, isDone: Bool = false,
                                            title: @escaping (Typed) -> String, withoutAmounts: ((Typed) -> Typed?)? = nil) -> some View {
        modifier(KeepsTyped(typed: typed, kind: kind, id: id, within: within, onAPage: onAPage, mayKeep: mayKeep, isDone: isDone,
                            withoutAmounts: withoutAmounts, title: title))
    }
}

/// A page with no Save, such as someone's own, which writes what is in its boxes as it goes. It writes as Inglenook stops
/// being in front too, and as it locks: a page that goes with the lock has no vault left to write to.
private struct SavesAsItGoes: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var id = UUID()
    let save: @MainActor () -> Void

    func body(content: Content) -> some View {
        content
            .onAppear { model.placeKeeper.joinSaver(id, save) }
            .onChange(of: scenePhase) { before, _ in if before == .active { saveNow() } }
            .onDisappear {
                model.placeKeeper.leaveSaver(id)
                saveNow()
            }
    }

    private func saveNow() { if model.state == .unlocked { save() } }
}

extension View {
    /// Writes what was typed on a page that has no Save: as it goes, as Inglenook stops being in front, and as it locks.
    /// - Parameter save: reads the page's `@State` as it is then, and does nothing where nothing has changed.
    func savesAsItGoes(_ save: @escaping @MainActor () -> Void) -> some View { modifier(SavesAsItGoes(save: save)) }
}

/// A form put back after a lock, on what was typed. What it was about is looked up again, never kept.
struct KeptFormView: View {
    @Environment(AppModel.self) private var model
    let kept: KeptTyped
    /// Told once it is saved, by the forms that say so.
    var onSaved: (() -> Void)?

    private var id: UUID? { kept.id.flatMap(UUID.init(uuidString:)) }
    private var within: UUID? { kept.within.flatMap(UUID.init(uuidString:)) }

    var body: some View {
        form.environment(\.keptForm, kept)
    }

    @ViewBuilder private var form: some View {
        let vault = model.vault
        switch kept.kind {
        case .aim:
            found(vault.aims.aims.first { $0.id == id }) { AimForm(subject: AimForm.Subject(aim: $0)) }
        case .dayOut:
            found(vault.outings.outings.first { $0.id == id }) { outing in if let outing { OutingForm(outing: outing) } else { KeptFormGone() } }
        case .visit:
            found(within.flatMap { vault.visitors.visitor($0) }) { visitor in if let visitor { ComingSheet(visitor: visitor) } else { KeptFormGone() } }
        case .first:
            found(vault.firsts.firsts.first { $0.id == id }) { FirstForm(subject: FirstForm.Subject(first: $0)) }
        case .question:
            found(vault.firsts.questions.first { $0.id == id }) { QuestionForm(subject: QuestionForm.Subject(question: $0)) }
        case .story:
            found(vault.stories.stories.first { $0.id == id }) { StoryForm(subject: StoryForm.Subject(story: $0)) }
        case .storyMoment:
            found(vault.stories.moments.first { $0.id == id }) { StoryMomentForm(subject: StoryMomentForm.Subject(storyID: within, moment: $0)) }
        case .gift:
            GiftDraftView(draft: GiftDraft())
        case .size:
            if let child = within.flatMap({ vault.profiles.profile($0) }) { SizeForm(child: child, what: kept.id ?? "", size: "") } else { KeptFormGone() }
        case .storedClothes:
            found(vault.house.clothes.stored.first { $0.id == id }) { StoredClothesForm(thing: $0) }
        case .replace:
            found(vault.house.replacing.first { $0.id == id }) { ReplaceForm(item: $0, idea: nil) }
        case .bins:
            BinsForm()
        case .reward:
            // A reward's identifier needn't be a UUID.
            let reward = vault.stars.rewards.first { $0.id == kept.id }
            if kept.id == nil || reward != nil { RewardForm(subject: RewardForm.Subject(reward)) } else { KeptFormGone() }
        case .favourite:
            found(vault.meals.favourites.first { $0.id == id }) { dish in if let dish { FavouriteEditor(favourite: dish) } else { KeptFormGone() } }
        case .dishList:
            DishListSheet { _ in }
        case .pantry:
            found(vault.meals.pantry.items.first { $0.id == id }) { item in
                if let item { NavigationStack { PantryItemEditor(item: item) } } else { KeptFormGone() }
            }
        case .eatsElsewhere:
            let there = vault.meals.eatsElsewhere.first { $0.id == id }
            if let entry = there ?? newElsewhere { NavigationStack { EatsElsewhereEditor(entry: entry, isNew: there == nil) } } else { KeptFormGone() }
        case .chatOption:
            if let chat = within, model.familyChat(chat) != nil { FamilyChatOptionForm(chatID: chat, draft: ChatOptionDraft()) {} } else { KeptFormGone() }
        case .nextWeek:
            NextWeekSheet()
        case .dinnerShopping:
            if let dish = id.flatMap({ vault.meals.plan.dish($0) }), let day = kept.within {
                DinnerShoppingSheet(dinner: ChosenDinners.Planned(id: dish.id, title: dish.title, day: day), chosen: ChosenDinners()) { _ in }
            } else {
                KeptFormGone()
            }
        case .bill:
            // Its reminder is read again a moment after the unlock, and the form shows once it is.
            let item = model.dueItems.first { $0.id == kept.id }
            if kept.id == nil || item != nil { BillForm(subject: BillForm.Subject(item: item), onSaved: onSaved) } else { KeptFormGone() }
        case .budgets:
            MoneyBudgetsForm(kept: model.moneyMonths ?? .empty)
        case .checkIn:
            if let checkIn = vault.checkIns.first(where: { $0.id == kept.id }) ?? newCheckIn { CheckInEditor(checkIn: checkIn) } else { KeptFormGone() }
        case .fact:
            if let item = vault.memory.first(where: { $0.id == id }) { NavigationStack { FactEditor(item: item) } } else { KeptFormGone() }
        case .way:
            found(vault.ways.ways.first { $0.id == id }) { way in NavigationStack { WayForm(way: way) } }
        case .collection:
            NewCollectionSheet { _ in }
        case .storyFriend:
            found(vault.storyFriends.friends.first { $0.id == id }) { StoryFriendForm(subject: StoryFriendForm.Subject(friend: $0)) }
        case .homeStory:
            // One being read has an identifier, and one still being made has none.
            if kept.id == nil { HomeStoryMaker(wish: StoryWish()) } else if let id, vault.storyFriends.story(id)?.state == .toRead { HomeStoryReadFirst(storyID: id) } else { KeptFormGone() }
        case .setupGuide:
            if let guide = SetupGuide(name: kept.id, person: within) { SetupGuideView(guide: guide) } else { KeptFormGone() }
        }
    }

    /// The form for a new one, or for the one that is still there. Without it, saving would add a second.
    @ViewBuilder private func found<Thing, Screen: View>(_ thing: Thing?, @ViewBuilder screen: (Thing?) -> Screen) -> some View {
        if kept.id == nil || thing != nil { screen(thing) } else { KeptFormGone() }
    }

    private var newElsewhere: EatsElsewhere? {
        guard let id, let person = model.mealPeople.first?.id else { return nil }
        return EatsElsewhere(id: id, person: person, place: "", weekdays: [], slots: [])
    }

    /// A new check-in keeps the identifier it started with, and opens as new.
    private var newCheckIn: CheckIn? {
        guard var checkIn = kept.read(CheckIn.self), case .own = checkIn.subject else { return nil }
        checkIn.subject = .own(question: "")
        return checkIn
    }
}

/// What the form was about has gone since, or isn't read yet.
private struct KeptFormGone: View {
    var body: some View {
        NavigationStack {
            List {
                Section {
                    EmptyState(title: "It isn't here any more", systemImage: "questionmark.folder",
                               message: "You were changing something when Inglenook locked, and it has been deleted since.")
                }
                .lookRows()
            }
            .lookPage()
            .wayOut(.close)
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 280)
        #endif
    }
}
