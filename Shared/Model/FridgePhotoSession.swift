import Foundation
import InglenookCore
import Observation

/// A few photos of the fridge and the foods found in them. In memory only, while its sheet is open and Inglenook is
/// unlocked: `clear` drops every copy of each picture on Done, on Cancel, at a lock and on Erase, and there is no
/// file, so none is left when Inglenook starts again. The original photo is never held here: it is drawn again first
/// (`FoodPhotoOnDevice.redraw`). With Fridge photos on, each picture also has the small copy that could go to Claude,
/// and `checked` once that has passed the checks: the one thing that can be sent (`AppModel+FridgeAsk.swift`).
@MainActor
@Observable
final class FridgePhotoSession {
    /// A photo drawn again, to look at while its foods are confirmed.
    struct Picture: Identifiable {
        let id = UUID()
        let drawn: FoodPhotoOnDevice.Drawn
        let place: FoodPlace
        /// Opened from the very bytes that would be sent, so what is on the screen is what would go.
        fileprivate(set) var shown: FoodPhotoOnDevice.Drawn?
        fileprivate(set) var findings: FoodPhotoFindings?
        fileprivate(set) var checked: CheckedPicture?
    }

    private(set) var pictures: [Picture] = []
    var finds = FridgeFinds()
    private(set) var isLooking = false
    /// What is being waited for, while `isLooking`.
    private(set) var waitingFor = ""
    private(set) var note: String?
    /// Where the next photo is of.
    var place = FoodPlace.fridge

    /// Goes up with each `clear`, so work that was waiting can tell its pictures have gone.
    @ObservationIgnored private(set) var turn = 0
    @ObservationIgnored private var work: Task<Void, Never>?

    var room: Int { max(0, FridgeFinds.mostPhotos - pictures.count) }

    func clear() {
        work?.cancel()
        work = nil
        turn += 1
        pictures = []
        finds = FridgeFinds()
        isLooking = false
        waitingFor = ""
        note = nil
        place = .fridge
    }

    func isCurrent(_ turn: Int) -> Bool { turn == self.turn }

    /// Runs one look at some photos, or one send, which `clear` stops part-way. One at a time.
    func look(_ words: String = "Looking at it on this device", _ job: @escaping @MainActor (Int) async -> Void) {
        guard !isLooking else { return }
        let mine = turn
        isLooking = true
        waitingFor = words
        note = nil
        work = Task { [weak self] in
            await job(mine)
            guard let self, self.isCurrent(mine) else { return }
            self.isLooking = false
        }
    }

    @discardableResult
    func hold(_ drawn: FoodPhotoOnDevice.Drawn, of place: FoodPlace) -> Picture.ID {
        let picture = Picture(drawn: drawn, place: place)
        pictures.append(picture)
        return picture.id
    }

    func picture(_ id: Picture.ID) -> Picture? { pictures.first { $0.id == id } }

    /// Until a new crop has been checked there is nothing of that picture that could be sent.
    func forgetChecks(of id: Picture.ID) {
        guard let index = pictures.firstIndex(where: { $0.id == id }) else { return }
        pictures[index].shown = nil
        pictures[index].findings = nil
        pictures[index].checked = nil
    }

    /// What the checks found in the copy that would go. `checked` is nil when anything stops it.
    func found(_ findings: FoodPhotoFindings, checked: CheckedPicture?, shown: FoodPhotoOnDevice.Drawn, in id: Picture.ID) {
        guard let index = pictures.firstIndex(where: { $0.id == id }) else { return }
        pictures[index].shown = shown
        pictures[index].findings = findings
        pictures[index].checked = checked
    }

    func say(_ words: String?) { note = words }
}
