import Foundation
import InglenookCore

// Keeping your place across a lock (Michael's decision, 23 Dec 2026). See `KeptPlace`.

/// A screen put back after a lock, pushed on the tab it was on (`reopenTab`).
enum ReopenedScreen: Equatable {
    case cleanUp
    case mealWeek(MealWeekPlace)
    case recipe(KeptRecipe)
    /// With nothing unsaved in it: in a shop the phone sleeps and wakes all the time (`KeptPlace.shoppingAt`).
    case shopping
    /// The guide to Emails that matter, which sends you to Shortcuts and back.
    case emailGuide
    /// What Apple may be sent, which sends you to Settings and back.
    case appleSharing
}

/// A form put back after a lock that opens as a sheet over the tabs.
struct ReopenedSheet: Identifiable {
    let id = UUID()
    let form: KeptForm
}

/// The Capture sheet put back after a lock, with its drafts, and the event or reminder form that was
/// open over it, if any.
struct ReopenedCapture: Identifiable {
    let id = UUID()
    let capture: KeptCapture
    let form: KeptForm?
    /// Its row on Home, when it was opened from there (`AwayResult`).
    var awayID: UUID?
}

/// What Siri, a Shortcut, a control or a tapped notification brought for Inglenook to open, not taken up yet.
@MainActor
enum HandedOver {
    static var isWaiting: Bool {
        let inbox = IntentInbox.shared
        if inbox.pendingPhrase != nil || inbox.pendingAsk != nil || inbox.pendingChore != nil || inbox.startTalking { return true }
        #if os(iOS)
        if ControlDoor.shared.wanted != nil { return true }
        #endif
        return inbox.pendingCapture != nil || NotificationResponder.shared.pendingCheckIn != nil || WorkoutDesk.shared.opens
    }
}

/// The screens on show that are part-way through some work, each with what to write into the kept
/// place as Inglenook locks. A screen joins as it appears and leaves as it goes while unlocked (see
/// `keepsPlaceOnLock`); a lock reads them all, then forgets them, as the screens go with it.
@MainActor
final class PlaceKeeper {
    typealias Write = @MainActor (inout KeptPlace) -> Void
    private var writers: [(id: UUID, isMoney: Bool, tab: AppTab?, write: Write)] = []
    /// The money form on show was sealed behind the money lock as money locked, so it isn't kept in the vault too.
    var moneyIsSealed = false
    /// What the screens write now goes into the vault, so with the money lock on it holds no amount.
    private(set) var isPacking = false
    /// The last screen to go had something unsaved.
    private var leftUnsaved = false
    /// The pages on show that save their own boxes as they go (`savesAsItGoes`).
    private var savers: [UUID: @MainActor () -> Void] = [:]

    func joinSaver(_ id: UUID, _ save: @escaping @MainActor () -> Void) { savers[id] = save }

    func leaveSaver(_ id: UUID) { savers[id] = nil }

    /// As Inglenook locks, while there is still a vault to save to.
    func saveAll() {
        for save in savers.values { save() }
        savers = [:]
    }

    /// - Parameter tab: the tab it is on. Nil for one over all of them.
    func join(_ id: UUID, isMoney: Bool = false, tab: AppTab?, _ write: @escaping Write) {
        writers.removeAll { $0.id == id }
        writers.append((id, isMoney, tab, write))
        if isMoney { moneyIsSealed = false }
        leftUnsaved = false
    }

    func leave(_ id: UUID) {
        guard let going = writers.first(where: { $0.id == id }) else { return }
        leftUnsaved = Self.holdsSomething(going.write)
        writers.removeAll { $0.id == id }
    }

    /// A tab's first page is on show, so the shopping list isn't over it. One put back after a lock wasn't told that it
    /// had gone, and came back once more after the next lock (seen on a simulator, 31 Dec 2026). Only the list, which has
    /// nothing to lose: a swipe back that is let go of brings the first page on for a moment too.
    func leaveShopping(on tab: AppTab) {
        writers.removeAll { writer in
            guard writer.tab == tab else { return false }
            var place = KeptPlace(savedAt: Date())
            writer.write(&place)
            return place.shoppingAt != nil && !place.holdsUnsaved
        }
    }

    /// Whether a screen on show, or one that went as another tab was chosen, has something unsaved.
    var holdsUnsaved: Bool { leftUnsaved || writers.contains { Self.holdsSomething($0.write) } }

    var hasMoneyForm: Bool { writers.contains { $0.isMoney } }

    /// The money form on show, with its amounts. Read while money is still open.
    func moneyForm() -> KeptTyped? {
        var place = KeptPlace(savedAt: Date())
        for writer in writers where writer.isMoney { writer.write(&place) }
        guard case .typed(let form)? = place.form else { return nil }
        return form
    }

    private static func holdsSomething(_ write: Write) -> Bool {
        var place = KeptPlace(savedAt: Date())
        write(&place)
        return place.holdsUnsaved
    }

    /// Writes each screen's place and its tab, the one that appeared last writing last, and forgets them.
    func pack(into place: inout KeptPlace) {
        isPacking = true
        for writer in writers where !(writer.isMoney && moneyIsSealed) {
            let before = place
            writer.write(&place)
            if place != before { place.tab = writer.tab?.place ?? place.tab }
        }
        isPacking = false
        writers = []
        leftUnsaved = false
        moneyIsSealed = false
    }
}

extension AppModel {
    /// As Inglenook locks: every screen's place, to go into the vault, sealed with the rest of it, and
    /// nothing readable left in memory. A Clean up place still waiting from before is carried over
    /// unless there's a newer one.
    func packKeptPlace() -> KeptPlace? {
        // One put back and still waiting for another sheet to close has had no screen to write its place.
        let waiting = sheetTurns.front == .kept ? nil : reopenSheet?.form ?? reopenCapture?.form
        let waitingCapture = sheetTurns.front == .kept ? nil : reopenCapture?.capture
        // One still waiting belongs on the tab nobody has gone to yet.
        let waitingTab = tabToShow
        forgetReopened()
        sealMoneyForm()
        var place = KeptPlace(savedAt: Date())
        if let packed = cleanup.packForLock() {
            place.cleanUp = packed.place
            place.scanKey = packed.scanKey
        }
        placeKeeper.pack(into: &place)
        shoppingSince = nil
        if place.form == nil, let waiting, !(waiting.isMoney && moneyLockIsOn) { place.form = waiting }
        if place.capture == nil { place.capture = waitingCapture }
        // What isn't on a tab, such as a form put back over them, is on the one in front.
        let tab = place.tab ?? (waitingTab ?? selectedTab).place
        // With nothing unsaved a lock leads to Home's day (Michael, 30 Dec 2026).
        selectedTab = .today
        leaveLetterToAway(&place)
        // With nothing typed, a question of your own sent and not yet answered is kept instead, so
        // leaving mid-answer doesn't lose it. One handed over by Siri or a Shortcut is not.
        // One that goes on is answered without you, and is in What Inglenook knows meanwhile.
        let unanswered = awayWork.carries(.question) ? nil : exchanges.last.flatMap { turn in
            (turn.result == nil || turn.cost != nil) && turn.error == nil && !turn.pasted && !turn.handedOver && turn.feature == .ask
                ? turn.question : nil
        }
        place.askDraft = KeptPlace.askDraft(typed: askDraft, unanswered: unanswered)
        askDraft = ""
        // A question typed in a private chat, or a form opened from one, goes with it.
        if privateChat != nil { place = place.withoutPrivateChat() }
        place.tab = place.opensAgain ? tab : nil
        return place.keeping(vault.keptPlace, now: place.savedAt)
    }

    /// Nothing is put back, or it is done with: a lock, or everything erased.
    func forgetReopened() {
        reopenScreen = nil
        reopenSheet = nil
        reopenCapture = nil
        reopenTab = .today
        tabToShow = nil
        tookHandedOver = false
        sheetTurns = SheetTurns()
    }

    /// After Face ID: puts the kept place back, reopens its screen or form on the tab it was on, and deletes it from the
    /// vault. One over a day old is deleted unread. A Clean up place that can't be put back now,
    /// because Photos is off, waits in What Inglenook knows until it can, until it expires, or until
    /// it is cleared there.
    func restoreKeptPlace() async {
        if let sealedAt = vault.moneyLock?.formKeptAt, KeptPlace(savedAt: sealedAt).isExpired(now: Date()) { dropKeptMoneyForm() }
        guard var kept = vault.keptPlace else { return }
        guard !kept.isExpired(now: Date()) else {
            forgetKeptPlace()
            return
        }
        // Something handed over chooses the tab itself, and what was put back opens over Home.
        let tab = tookHandedOver || HandedOver.isWaiting ? nil : AppTab(kept.tab ?? .home)
        reopenTab = tab ?? .today
        if let draft = kept.askDraft {
            askDraft = draft
            // Whether any of it was pasted wasn't kept, so it is taken as pasted: the stricter reading.
            askDraftPasted = true
            kept.askDraft = nil
        }
        if let capture = kept.capture {
            // The Capture sheet opens again, and a form open over it opens over it again. With
            // Capture switched off meanwhile, its drafts are dropped.
            let form: KeptForm?
            switch kept.form {
            case .event, .reminder, .typed: form = kept.form
            default: form = nil
            }
            if captureOn { reopenCapture = ReopenedCapture(capture: capture, form: form) }
            kept.capture = nil
            if form != nil { kept.form = nil }
        }
        switch kept.form {
        case .event, .reminder, .typed:
            reopenSheet = kept.form.map { ReopenedSheet(form: $0) }
        case .recipe(let recipe):
            reopenScreen = .recipe(recipe)
        case .book:
            if booksOpen { reopenSheet = kept.form.map { ReopenedSheet(form: $0) } }
        case nil:
            break
        }
        kept.form = nil
        goToReopened(tab)
        if let job = kept.collectionJob {
            // Only one kept by an older version. Its collection's page and Home say there is something to look through.
            let mark = openMark
            await restoreCollectionJob(job)
            guard stillOpen(mark) else { return }
            takeUpCollectionJob(job)
            kept.collectionJob = nil
        }
        if let week = kept.mealWeek {
            // One kept by an earlier build may hold only the week, with nothing unsaved in it.
            if week.dish != nil { reopenScreen = .mealWeek(week) }
            kept.mealWeek = nil
            goToReopened(tab)
        }
        if let place = kept.cleanUp, vault.policy.allows(.read, on: .photos), photos.allowed {
            let mark = openMark
            await cleanup.restore(place, scanKey: kept.scanKey)
            // Locked meanwhile: the place is still in the vault, packed again by the lock, and this
            // older copy mustn't write over it.
            guard stillOpen(mark) else { return }
            kept.cleanUp = nil
            reopenScreen = .cleanUp
            goToReopened(tab)
        }
        if kept.cleanUp == nil { kept.scanKey = nil }
        // Anything unsaved comes first, and the list is a tap away.
        if reopenScreen == nil, kept.bringsBackShopping(now: Date()) {
            shoppingSince = kept.shoppingAt
            reopenScreen = .shopping
            goToReopened(tab)
        }
        kept.shoppingAt = nil
        let left = kept.isEmpty ? nil : kept
        if left != vault.keptPlace { update { $0.keptPlace = left } }
    }

    /// Goes to the tab something was put back on. With nothing to open, Home's day stays.
    private func goToReopened(_ tab: AppTab?) {
        if reopenScreen != nil || reopenSheet != nil || reopenCapture != nil { tabToShow = tab }
    }

    /// The guide to Emails that matter was on screen as Inglenook locked: making the automation means going to Shortcuts,
    /// which locks it. It opens again on the tab it was on, once, after anything unsaved.
    func reopenEmailGuide() {
        guard savedEmails.guideIsOpen else { return reopenAppleSharing() }
        AppleSharingDesk.shared.isOpen = false
        savedEmails.guideIsOpen = false
        guard reopenScreen == nil else { return }
        let tab = tookHandedOver || HandedOver.isWaiting ? nil : savedEmails.guideTab
        reopenTab = tab ?? .today
        reopenScreen = .emailGuide
        // A form put back has its own tab.
        if reopenSheet == nil, reopenCapture == nil { goToReopened(tab) }
    }

    /// The same for What Apple may be sent, whose steps are in Apple's Settings.
    private func reopenAppleSharing() {
        let desk = AppleSharingDesk.shared
        guard desk.isOpen else { return }
        desk.isOpen = false
        guard reopenScreen == nil else { return }
        let tab = tookHandedOver || HandedOver.isWaiting ? nil : desk.tab
        reopenTab = tab ?? .today
        reopenScreen = .appleSharing
        if reopenSheet == nil, reopenCapture == nil { goToReopened(tab) }
    }

    /// Another tab was chosen: a screen put back after a lock has been seen, so it isn't there again on its tab,
    /// unless something in it is still unsaved.
    func putAwayReopenedScreen() {
        guard let screen = reopenScreen, !placeKeeper.holdsUnsaved else { return }
        if screen == .cleanUp, !cleanup.chosen.isEmpty { return }
        reopenScreen = nil
    }

    /// Settings, Privacy, What Inglenook knows: Clear.
    func forgetKeptPlace() {
        dropKeptMoneyForm()
        guard vault.keptPlace != nil else { return }
        update { $0.keptPlace = nil }
    }
}
