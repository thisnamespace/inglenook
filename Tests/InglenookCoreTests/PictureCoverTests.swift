import Foundation
import Testing
@testable import InglenookCore

/// What is painted over in a picture before it may go, and what still stops it (rule 8, agreed 2 Jan 2027).
@Suite("Covering faces, pages and codes")
struct PictureCoverTests {
    private let face = SeenBox(x: 0.1, y: 0.6, width: 0.1, height: 0.1)

    private func found(_ change: (inout FoodPhotoFindings) -> Void) -> FoodPhotoFindings {
        var findings = FoodPhotoTests.findings(FoodPhotoTests.clean(), text: [])
        change(&findings)
        return findings
    }

    @Test func aFaceIsCoveredAndThePlateGoes() {
        let before = found { $0.faces = 1; $0.people = 1; $0.facePlaces = [face]; $0.peoplePlaces = [SeenBox(x: 0, y: 0.1, width: 0.3, height: 0.6)] }
        let places = PictureCover.places(before, for: .food)
        #expect(places.covers == [.face])
        // The head is the face's own place, so it is covered once, with room round it.
        #expect(places.boxes.count == 1 && places.boxes[0].width > face.width)
        #expect(PictureCover.leavesEnough(places.boxes))
        var after = found { $0.people = 1 }
        after.covered = places.covers
        #expect(FoodPhotoCheck.stops(after).isEmpty)
        // A face that is still there stops it, covered or not.
        after.faces = 1
        #expect(FoodPhotoCheck.stops(after) == [.face])
    }

    @Test func someoneTurnedAwayHasTheirHeadCovered() {
        let places = PictureCover.places(found { $0.people = 1; $0.peoplePlaces = [SeenBox(x: 0.2, y: 0, width: 0.3, height: 0.9)] }, for: .question)
        #expect(places.covers == [.face] && places.boxes.count == 1)
        #expect(places.boxes[0].y > 0.5)
    }

    @Test func aTicketsCodeIsCoveredAndAPacketsBarcodeIsNot() {
        let findings = found { $0.codes = ["https://example.com/ticket", "5000112637922"]; $0.codePlaces = [face, SeenBox(x: 0.7, y: 0.1, width: 0.1, height: 0.1)] }
        let places = PictureCover.places(findings, for: .food)
        #expect(places.covers == [.code] && places.boxes.count == 1)
        #expect(FoodPhotoCheck.stops(found { $0.codes = ["5000112637922"] }).isEmpty)
        #expect(FoodPhotoCheck.stops(findings) == [.code])
    }

    @Test func aCardsNumberIsCoveredInAQuestionAndTheRestIsLeft() {
        let findings = found { $0.text = ["4111 1111", "1111 1111", "Blue kettle"]; $0.textPlaces = [face, face, face] }
        let places = PictureCover.places(findings, for: .question)
        #expect(places.covers == [.secret] && places.boxes.count == 2)
    }

    /// A letter is often what the person is asking about, so there it is asked about and not covered.
    @Test func aLetterIsCoveredBesideAMealAndNotInAQuestion() {
        let findings = found { $0.document = 0.95; $0.text = ["Dear parents and carers of Year 3"]; $0.textPlaces = [face] }
        #expect(PictureCover.places(findings, for: .food).covers == [.page])
        #expect(PictureCover.places(findings, for: .question).boxes.isEmpty)
        var after = found { $0.document = 0.95 }
        after.covered = [.page]
        #expect(FoodPhotoCheck.stops(after).isEmpty)
        // Writing that can still be read stops it.
        after.text = ["Dear parents and carers of Year 3"]
        #expect(FoodPhotoCheck.stops(after) == [.document])
    }

    @Test func aFaceIsLeftOnlyWhenAsked() {
        let findings = found { $0.faces = 1; $0.facePlaces = [face] }
        #expect(PictureCover.places(findings, for: .question, leavingFaces: true).boxes.isEmpty)
        #expect(AskAttachments.looked(at: FoodPhotoTests.clean(), findings: findings).found == [.person])
    }

    @Test func aCheckThatDidNotRunCoversNothingAndStopsIt() {
        let findings = found { $0.faces = nil; $0.codes = ["x"]; $0.codePlaces = [face] }
        #expect(PictureCover.places(findings, for: .food).boxes.isEmpty)
        #expect(FoodPhotoCheck.stops(findings) == [.notChecked])
    }

    @Test func aPictureThatWouldBeAllCoverIsNotWorthSending() {
        #expect(!PictureCover.leavesEnough([SeenBox(x: 0, y: 0, width: 1, height: 1)]))
        #expect(PictureCovered.words([]) == nil)
        #expect(PictureCovered.words([.code, .face]) == "Inglenook covered a face and a code on this device, so Claude can't see them.")
    }
}

/// An answer is mended and not thrown away (rule 13).
@Suite("Keeping what can be used in an answer")
struct KeepingAnswersTests {
    @Test func aListKeepsWhatCanBeRead() {
        let reply = #"Here: {"drafts": [{"kind":"event","title":"Trip, \"big\" one","start":"2027-01-14"}, {"kind":"event"}, {"kind":"reminder","title":"Return form","start":"2027-01-20","end":7,}, ]}"#
        #expect(CaptureBrain.found(in: reply)?.map(\.title) == ["Trip, \"big\" one", "Return form"])
        // Cut off part-way: the whole ones are kept.
        #expect(CaptureBrain.found(in: #"{"drafts": [{"kind":"event","title":"Trip","start":"2027-01-14"}, {"kind":"event","title":"Foot"#)?.map(\.title) == ["Trip"])
        #expect(CaptureBrain.found(in: #"{"drafts": []}"#)?.isEmpty == true)
        #expect(CaptureBrain.found(in: "Sorry, I can't.") == nil)
    }

    @Test func aStickerKeepsItsPlainShapes() throws {
        func drawing(_ bad: String) -> Data {
            Data(##"{"shapes":[{"type":"circle","cx":50,"cy":50,"r":30,"fill":"#7B3FE4"},{"type":"rect","x":1,"y":1,"width":9,"height":9,"fill":"#000000"},\##(bad)]}"##.utf8)
        }
        #expect(try StickerDrawing(keepingPlainShapesIn: drawing(##"{"type":"text","x":1,"y":1,"fill":"#000000"}"##)).shapes.count == 2)
        #expect(throws: StickerDrawing.Refusal.self) {
            try StickerDrawing(keepingPlainShapesIn: Data(##"{"shapes":[{"type":"image"},{"type":"circle","cx":50,"cy":50,"r":30,"fill":"#7B3FE4"}]}"##.utf8))
        }
    }

    @Test func anAnswerThatWasDeclinedSaysSo() {
        let declined: [(BrainKind, String)] = [
            (.claude, #"{"stop_reason":"refusal","content":[]}"#),
            (.openAI, #"{"choices":[{"finish_reason":"stop","message":{"content":null,"refusal":"No."}}]}"#),
            (.gemini, #"{"promptFeedback":{"blockReason":"SAFETY"}}"#),
            (.gemini, #"{"candidates":[{"finishReason":"SAFETY"}]}"#)
        ]
        for (kind, json) in declined {
            #expect(throws: BrainError.declined) { try BrainRequest.text(from: Data(json.utf8), kind: kind) }
        }
        #expect(BrainRouting.reason(BrainError.declined, brain: BrainSettings(kind: .claude)).contains("chose not to answer"))
    }

    /// The reason a second try is given never says who can't have what.
    @Test func askingAgainSaysWhatToPutRight() {
        let first = CraftAsk.reading("Sure!", from: "Claude", materials: [], children: [], now: Date(), calendar: .current)
        #expect(first.again?.contains("form asked for") == true)
        #expect(AskAgain.words("Foods", first.again).hasPrefix("Foods\n\n"))
    }
}
