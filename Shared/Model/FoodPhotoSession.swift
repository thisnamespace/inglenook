import Foundation
import InglenookCore
import Observation

/// One food photo and the meal being made from it. In memory only, while its sheet is open and Inglenook is
/// unlocked: `clear` drops every copy of the picture when the meal is saved, on Cancel, at a lock and on
/// Erase, and there is no file, so none is left when Inglenook starts again. The original photo is never held here:
/// it is drawn again first (`FoodPhotoOnDevice`).
@MainActor
@Observable
final class FoodPhotoSession {
    enum Busy {
        case looking, asking, saving

        var words: String {
            switch self {
            case .looking: "Looking at it on this device"
            case .asking: "Asking Claude"
            case .saving: "Saving"
            }
        }
    }

    /// Whether the meal is one on today's plan. It has to be said when there is one it could be, so that a
    /// planned meal is never counted twice.
    enum Which: Hashable {
        case notSaid, notPlanned
        case planned(FoodPhotos.PlannedDish.ID)
    }

    /// A meal just saved, for Undo.
    struct Saved {
        let meal: PhotoMeal
        /// It was already marked eaten, with the recipe's own figures in Health.
        let wasEaten: Bool
        /// The figure that went to Health, or nil when none did.
        let figure: Int?
    }

    /// The photo drawn again, larger than what may go, to crop from.
    private(set) var whole: FoodPhotoOnDevice.Drawn?
    /// What would go: small, and only pixels.
    private(set) var clean: CleanPicture?
    /// `clean`, opened from those very bytes, so what is on the screen is what would be sent.
    private(set) var shown: FoodPhotoOnDevice.Drawn?
    private(set) var findings: FoodPhotoFindings?
    /// Set only once the checks have passed. The one thing that can be sent.
    private(set) var checked: CheckedPicture?
    private(set) var busy: Busy?
    /// Typing the foods in, with no photo.
    private(set) var typing = false
    private(set) var note: String?
    var draft = PhotoMealDraft()
    var mark: PhotoMealMark?
    var which = Which.notSaid
    /// Whether the figure goes to Apple Health, when it may be written to.
    var toHealth = true
    var saved: Saved?
    /// Opened from Home after the person had left: when the meal was eaten, which is the day it is logged on, and the row
    /// it came from. The picture has gone.
    private(set) var eaten: Date?
    private(set) var awayID: AwayResult.ID?
    @ObservationIgnored private var opened: PhotoMealDraft?

    /// Goes up with each new picture and each `clear`, so work that was waiting can tell its picture has gone.
    @ObservationIgnored private(set) var turn = 0
    @ObservationIgnored private var work: Task<Void, Never>?

    var hasStarted: Bool { whole != nil || typing || eaten != nil }
    /// Something here would be lost by closing it. What was opened from Home stays there as it was.
    var hasChanges: Bool { opened.map { $0 != draft } ?? !draft.foods.isEmpty }

    func clear() {
        work?.cancel()
        work = nil
        turn += 1
        whole = nil
        clean = nil
        shown = nil
        findings = nil
        checked = nil
        busy = nil
        typing = false
        note = nil
        draft = PhotoMealDraft()
        mark = nil
        which = .notSaid
        toHealth = true
        saved = nil
        eaten = nil
        awayID = nil
        opened = nil
    }

    /// The foods named while the person was away, to check as ever.
    func reopen(_ foods: [PlateFood], eaten: Date, for id: AwayResult.ID) {
        clear()
        draft.setFoods(foods)
        opened = draft
        self.eaten = eaten
        awayID = id
    }

    func isCurrent(_ turn: Int) -> Bool { turn == self.turn }

    /// Runs one piece of work, which `clear` stops part-way: a send that is still going is cut off.
    func run(_ busy: Busy, _ job: @escaping @MainActor (Int) async -> Void) {
        work?.cancel()
        turn += 1
        let mine = turn
        self.busy = busy
        note = nil
        work = Task { [weak self] in
            await job(mine)
            guard let self, self.isCurrent(mine) else { return }
            self.busy = nil
        }
    }

    /// Saving has no work to cut off part-way: once Health has been asked, its answer is waited for.
    func startSaving() {
        busy = .saving
        note = nil
    }

    func stopSaving(_ words: String) {
        busy = nil
        note = words
    }

    func startTyping() {
        clear()
        typing = true
        draft.addFood()
    }

    func hold(_ drawn: FoodPhotoOnDevice.Drawn) { whole = drawn }

    /// A new picture to look at: whatever was found in the one before doesn't count for this one.
    func look(at picture: CleanPicture, shown drawn: FoodPhotoOnDevice.Drawn) {
        clean = picture
        shown = drawn
        findings = nil
        checked = nil
    }

    func forgetPicture() {
        clean = nil
        shown = nil
        findings = nil
        checked = nil
    }

    func found(_ findings: FoodPhotoFindings) {
        guard let clean, findings.picture == clean.id else { return }
        self.findings = findings
        checked = CheckedPicture(clean, findings: findings)
    }

    func say(_ words: String?) { note = words }
}
