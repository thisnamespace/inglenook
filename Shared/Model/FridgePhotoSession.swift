import Foundation
import InglenookCore
import Observation

/// A few photos of the fridge and the foods found in them. In memory only, while its sheet is open and Inglenook is
/// unlocked: `clear` drops every copy of each picture on Done, on Cancel, at a lock and on Erase, and there is no
/// file, so none is left when Inglenook starts again. The original photo is never held here: it is drawn again first
/// (`FoodPhotoOnDevice.redraw`). Nothing here can be sent.
@MainActor
@Observable
final class FridgePhotoSession {
    /// A photo drawn again, to look at while its foods are confirmed.
    struct Picture: Identifiable {
        let id = UUID()
        let drawn: FoodPhotoOnDevice.Drawn
    }

    private(set) var pictures: [Picture] = []
    var finds = FridgeFinds()
    private(set) var isLooking = false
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
        note = nil
        place = .fridge
    }

    func isCurrent(_ turn: Int) -> Bool { turn == self.turn }

    /// Runs one look at some photos, which `clear` stops part-way. One at a time.
    func look(_ job: @escaping @MainActor (Int) async -> Void) {
        guard !isLooking else { return }
        let mine = turn
        isLooking = true
        note = nil
        work = Task { [weak self] in
            await job(mine)
            guard let self, self.isCurrent(mine) else { return }
            self.isLooking = false
        }
    }

    func hold(_ drawn: FoodPhotoOnDevice.Drawn) { pictures.append(Picture(drawn: drawn)) }

    func say(_ words: String?) { note = words }
}
