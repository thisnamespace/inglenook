import Foundation
import Testing
@testable import InglenookCore

/// Batch 6: VoiceOver hears a question sent, an answer arriving and a turn failing.
@Suite("Turn announcement")
struct TurnAnnouncementTests {
    let first = UUID()
    let second = UUID()

    @Test("A new question is announced as sent")
    func newQuestion() {
        let words = TurnAnnouncement.words(from: nil, to: .init(id: first, stage: .waiting))
        #expect(words == TurnAnnouncement.sent)
    }

    @Test("An answer arriving is announced")
    func answerArrives() {
        let words = TurnAnnouncement.words(from: .init(id: first, stage: .waiting),
                                           to: .init(id: first, stage: .answered))
        #expect(words == TurnAnnouncement.answered)
    }

    @Test("A turn that failed is announced")
    func failure() {
        let words = TurnAnnouncement.words(from: .init(id: first, stage: .waiting),
                                           to: .init(id: first, stage: .failed))
        #expect(words == TurnAnnouncement.failed)
    }

    @Test("A second question after an answer is announced as sent")
    func secondQuestion() {
        let words = TurnAnnouncement.words(from: .init(id: first, stage: .answered),
                                           to: .init(id: second, stage: .waiting))
        #expect(words == TurnAnnouncement.sent)
    }

    @Test("A pasted answer, a new turn already answered, is announced as an answer")
    func pastedAnswer() {
        let words = TurnAnnouncement.words(from: .init(id: first, stage: .answered),
                                           to: .init(id: second, stage: .answered))
        #expect(words == TurnAnnouncement.answered)
    }

    @Test("Nothing is said when nothing changed or the conversation was cleared")
    func silence() {
        let mark = TurnAnnouncement.Mark(id: first, stage: .answered)
        #expect(TurnAnnouncement.words(from: mark, to: mark) == nil)
        #expect(TurnAnnouncement.words(from: mark, to: nil) == nil)
        #expect(TurnAnnouncement.words(from: nil, to: nil) == nil)
    }

    @Test("The stage follows an answer first, then an error")
    func stageFromTurn() {
        #expect(TurnAnnouncement.Mark(id: first, answered: false, failed: false).stage == .waiting)
        #expect(TurnAnnouncement.Mark(id: first, answered: true, failed: false).stage == .answered)
        #expect(TurnAnnouncement.Mark(id: first, answered: false, failed: true).stage == .failed)
    }
}
