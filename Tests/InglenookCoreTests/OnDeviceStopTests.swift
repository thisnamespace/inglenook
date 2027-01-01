import Foundation
import Testing
@testable import InglenookCore

struct OnDeviceStopTests {
    private enum Invented: Error { case exceededContextWindowSize(Int), rateLimited, guardrailViolation(String) }

    @Test func itSaysWhatToDoInPlainWords() {
        #expect(OnDeviceStop(Invented.exceededContextWindowSize(9)) == .tooLong && OnDeviceStop(Invented.rateLimited) == .busy)
        #expect(OnDeviceStop(Invented.guardrailViolation("unsafe")) == .declined)
        let words = BrainRouting.reason(OnDeviceStop.declined, brain: BrainSettings(kind: .onDevice))
        #expect(words.contains("another way") && !words.contains("unsafe"))
    }

    @Test func aPlainAnswerToACaptureIsReadAsAFormIs() {
        let reply = "Here you are: {\"drafts\": [{\"kind\": \"event\", \"title\": \"School trip\", \"start\": \"2027-01-14\"}]}"
        #expect(CaptureBrain.found(in: reply)?.map(\.title) == ["School trip"])
        #expect(CaptureBrain.found(in: "{\"drafts\": []}") == [] && CaptureBrain.found(in: "I can't help with that.") == nil)
    }
}
