import Foundation
import InglenookCore

// The children's clothes (30 Dec 2026): the sizes they are in, what they need and what is put away, with the rest of
// the house (`ClothesBook`). For adults only: a device that is a child's own has none of it. No brain is shown it, and
// nothing new is looked up.
extension AppModel {
    /// The children it is about, or none on a child's own device.
    var clothesChildren: [FamilyProfile] { ClothesBook.children(in: vault.profiles) }

    var clothes: ClothesBook { vault.house.clothes }

    /// Changes the clothes and nothing else. Returns why not, in words for the screen, or nil.
    @discardableResult
    func changeClothes(_ change: (inout ClothesBook) throws -> Void) -> String? {
        changeHouse { try $0.changeClothes(change) }
    }

    func noteSize(_ size: String, what: String, for id: FamilyProfile.ID) {
        changeClothes { $0.note(size, what: what, for: id, now: Date(), calendar: .current) }
    }

    /// Moves something needed to Gift ideas. What to say about it.
    func makeGift(of thing: NeededThing, for child: FamilyProfile) -> String {
        var went = false
        update { went = $0.makeGift(of: thing, for: child, now: Date()) }
        return went ? "Moved to Gift ideas, only for you." : "It couldn't be added to Gift ideas."
    }

    /// Puts "Pass on or sell the age 3 to 4 clothes" in Reminders, on the person's own tap. Why not, or nil.
    func passOn(_ old: GrownOutOf) -> String? {
        do {
            _ = try saveReminder(ReminderDraft(title: old.toDo), listID: nil)
            changeClothes { $0.dealtWith(old) }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// "Ella's in age 4 to 5 now", "Ella's pyjamas are too small", "What size shoes is Ella?", in the person's own
    /// words. False for anything not wholly understood. The answer is no history for a brain.
    func answerClothes(_ text: String, exchange id: Exchange.ID, spoken: Bool) -> Bool {
        guard let said = ClothesWords.read(text, children: clothesChildren) else { return false }
        let now = Date(), calendar = Calendar.current
        func name(_ child: FamilyProfile.ID) -> String { vault.profiles.profile(child)?.name ?? "They" }
        let words: String
        switch said {
        case .size(let child, let what, let size):
            noteSize(size, what: what, for: child)
            guard let worn = clothes.child(child).size(what) else { return false }
            let waiting = clothes.waiting(for: child)
            words = ClothesSays.answer(size: worn, name: name(child), waiting: waiting)
            // Said now, so home needn't say it again.
            changeClothes { book in for thing in waiting { book.saidWaiting(thing.id, for: child) } }
        case .tooSmall(let child, let what), .needsMore(let child, let what):
            let isUp = if case .tooSmall = said { true } else { false }
            var needed: NeededThing?
            changeClothes { needed = $0.need(what, sizeUp: isUp, for: child) }
            guard let needed else { return false }
            words = ClothesSays.answer(needed: needed, name: name(child))
        case .stillFits(let child, let kind):
            changeClothes { $0.mark(kind, .fine, for: child, now: now, calendar: calendar) }
            words = "Noted: \(name(child)), \(kind.label.lowercased()) still fine."
        case .whatSize(let child, let shoes):
            guard let answer = ClothesSays.answer(sizeOf: clothes.child(child), name: name(child), shoes: shoes) else { return false }
            words = answer
        case .whatIsNeeded(let child):
            guard let answer = ClothesSays.answer(needs: clothes.child(child), name: name(child)) else { return false }
            words = answer
        }
        answer(id, reply: words, web: nil, plainly: true)
        if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice) }
        return true
    }
}
