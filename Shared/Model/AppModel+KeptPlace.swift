import Foundation
import InglenookCore

// Keeping your place across a lock (Michael's decision, 23 Dec 2026). See `KeptPlace`.

/// A screen put back after a lock, pushed over Home's day.
enum ReopenedScreen: Equatable {
    case cleanUp
    case mealWeek(MealWeekPlace)
    case recipe(KeptRecipe)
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
}

/// The screens on show that are part-way through some work, each with what to write into the kept
/// place as Inglenook locks. A screen joins as it appears and leaves as it goes while unlocked (see
/// `keepsPlaceOnLock`); a lock reads them all, then forgets them, as the screens go with it.
@MainActor
final class PlaceKeeper {
    typealias Write = @MainActor (inout KeptPlace) -> Void
    private var writers: [(id: UUID, isMoney: Bool, write: Write)] = []
    /// The money form on show was sealed behind the money lock as money locked, so it isn't kept in the vault too.
    var moneyIsSealed = false
    /// The last screen to go had something unsaved.
    private var leftUnsaved = false

    func join(_ id: UUID, isMoney: Bool = false, _ write: @escaping Write) {
        writers.removeAll { $0.id == id }
        writers.append((id, isMoney, write))
        if isMoney { moneyIsSealed = false }
        leftUnsaved = false
    }

    func leave(_ id: UUID) {
        guard let going = writers.first(where: { $0.id == id }) else { return }
        leftUnsaved = Self.holdsSomething(going.write)
        writers.removeAll { $0.id == id }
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
        return !place.isEmpty
    }

    /// Writes each screen's place, the one that appeared last writing last, and forgets them.
    func pack(into place: inout KeptPlace) {
        for writer in writers where !(writer.isMoney && moneyIsSealed) { writer.write(&place) }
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
        reopenScreen = nil
        reopenSheet = nil
        reopenCapture = nil
        reopenSetUp = false
        sealMoneyForm()
        var place = KeptPlace(savedAt: Date())
        if let packed = cleanup.packForLock() {
            place.cleanUp = packed.place
            place.scanKey = packed.scanKey
        }
        placeKeeper.pack(into: &place)
        // A lock leads to Home's day, and only what was unsaved comes back, over it (Michael, 30 Dec 2026). The
        // set-up guide lives in Settings, so part-way through it that is where it comes back.
        if place.setUp == nil || selectedTab != .settings { selectedTab = .today }
        place.collectionJob = packCollectionJob()
        // With nothing typed, a question of your own sent and not yet answered is kept instead, so
        // leaving mid-answer doesn't lose it. One handed over by Siri or a Shortcut is not.
        let unanswered = exchanges.last.flatMap { turn in
            (turn.result == nil || turn.cost != nil) && turn.error == nil && !turn.pasted && !turn.handedOver && turn.feature == .ask
                ? turn.question : nil
        }
        place.askDraft = KeptPlace.askDraft(typed: askDraft, unanswered: unanswered)
        askDraft = ""
        // A question typed in a private chat, or a form opened from one, goes with it.
        if privateChat != nil { place = place.withoutPrivateChat() }
        return place.keeping(vault.keptPlace, now: place.savedAt)
    }

    /// After Face ID: puts the kept place back, reopens its screen or form, and deletes it from the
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
        // The set-up guide opens again if Settings was in front. If not, its place waits in What Inglenook knows until the
        // guide is opened, which takes it (`takeSetUpPlace`).
        if kept.setUp != nil, selectedTab == .settings { reopenSetUp = true }
        if let job = kept.collectionJob {
            // Its collection's page says there is something to look through.
            let mark = openMark
            await restoreCollectionJob(job)
            guard stillOpen(mark) else { return }
            kept.collectionJob = nil
        }
        if let week = kept.mealWeek {
            // One kept by an earlier build may hold only the week, with nothing unsaved in it.
            if week.dish != nil { reopenScreen = .mealWeek(week) }
            kept.mealWeek = nil
        }
        if let place = kept.cleanUp, vault.policy.allows(.read, on: .photos), photos.allowed {
            let mark = openMark
            await cleanup.restore(place, scanKey: kept.scanKey)
            // Locked meanwhile: the place is still in the vault, packed again by the lock, and this
            // older copy mustn't write over it.
            guard stillOpen(mark) else { return }
            kept.cleanUp = nil
            reopenScreen = .cleanUp
        }
        if kept.cleanUp == nil { kept.scanKey = nil }
        // The guide may have taken its place while the rest was put back.
        kept.setUp = vault.keptPlace?.setUp
        let left = kept.isEmpty ? nil : kept
        if left != vault.keptPlace { update { $0.keptPlace = left } }
    }

    /// Another tab was chosen: a screen put back after a lock has been seen, so it isn't there again on Home,
    /// unless something in it is still unsaved.
    func putAwayReopenedScreen() {
        guard let screen = reopenScreen, !placeKeeper.holdsUnsaved else { return }
        if screen == .cleanUp, !cleanup.chosen.isEmpty { return }
        reopenScreen = nil
    }

    /// Where the set-up guide was, for the guide to open on, and out of the vault.
    func takeSetUpPlace() -> SetUpPlace? {
        reopenSetUp = false
        guard var kept = vault.keptPlace, let setUp = kept.setUp else { return nil }
        let isOld = kept.isExpired(now: Date())
        kept.setUp = nil
        let left = kept.isEmpty ? nil : kept
        update { $0.keptPlace = left }
        return isOld ? nil : setUp
    }

    /// Settings, What Inglenook knows: Clear.
    func forgetKeptPlace() {
        dropKeptMoneyForm()
        guard vault.keptPlace != nil else { return }
        update { $0.keptPlace = nil }
    }
}
