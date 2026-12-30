import Foundation
import InglenookCore

// Keeping your place across a lock (Michael's decision, 23 Dec 2026). See `KeptPlace`.

/// A screen put back after a lock, pushed on the tab that was in front.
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
    /// Its row on Home, when it was opened from there (`AwayResult`).
    var awayID: UUID?
}

/// The screens on show that are part-way through some work, each with what to write into the kept
/// place as Inglenook locks. A screen joins as it appears and leaves as it goes while unlocked (see
/// `keepsPlaceOnLock`); a lock reads them all, then forgets them, as the screens go with it.
@MainActor
final class PlaceKeeper {
    typealias Write = @MainActor (inout KeptPlace) -> Void
    private var writers: [(id: UUID, write: Write)] = []

    func join(_ id: UUID, _ write: @escaping Write) {
        writers.removeAll { $0.id == id }
        writers.append((id, write))
    }

    func leave(_ id: UUID) {
        writers.removeAll { $0.id == id }
    }

    /// Writes each screen's place, the one that appeared last writing last, and forgets them.
    func pack(into place: inout KeptPlace) {
        for writer in writers { writer.write(&place) }
        writers = []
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
        var place = KeptPlace(savedAt: Date())
        if let packed = cleanup.packForLock() {
            place.cleanUp = packed.place
            place.scanKey = packed.scanKey
        }
        placeKeeper.pack(into: &place)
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
        return place.keeping(vault.keptPlace, now: place.savedAt)
    }

    /// After Face ID: puts the kept place back, reopens its screen or form, and deletes it from the
    /// vault. One over a day old is deleted unread. A Clean up place that can't be put back now,
    /// because Photos is off, waits in What Inglenook knows until it can, until it expires, or until
    /// it is cleared there.
    func restoreKeptPlace() async {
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
            case .event, .reminder: form = kept.form
            default: form = nil
            }
            if captureOn { reopenCapture = ReopenedCapture(capture: capture, form: form) }
            kept.capture = nil
            if form != nil { kept.form = nil }
        }
        switch kept.form {
        case .event, .reminder:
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
            // Only one kept by an older version. Its collection's page and Home say there is something to look through.
            let mark = openMark
            await restoreCollectionJob(job)
            guard stillOpen(mark) else { return }
            takeUpCollectionJob(job)
            kept.collectionJob = nil
        }
        if let week = kept.mealWeek {
            reopenScreen = .mealWeek(week)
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
        guard vault.keptPlace != nil else { return }
        update { $0.keptPlace = nil }
    }
}
