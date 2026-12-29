import Testing
@testable import InglenookCore

@Suite("Talking over Inglenook")
struct InterruptionTests {
    private let saying = "Swimming is at half past four on Tuesday, and Pip needs her kit."

    @Test("Its own voice in the microphone never stops it", arguments: [
        "swimming is at half past four", "half past four on Tuesday and Pip", "Pip needs her kit", "", "four",
    ])
    func itself(_ heard: String) {
        #expect(Interruption.read(heard, over: saying) == .carryOn)
    }

    @Test("Nor does a nod", arguments: ["mm", "Yeah", "Okay, right", "uh huh"])
    func nods(_ heard: String) {
        #expect(Interruption.read(heard, over: saying) == .carryOn)
    }

    @Test("One stray word is not enough")
    func stray() {
        #expect(Interruption.read("banana", over: saying) == .carryOn)
        #expect(Interruption.read("banana", over: "") == .carryOn)
    }

    @Test("Something else is you", arguments: ["actually what about Thursday", "can you move it", "no I meant Ella"])
    func you(_ heard: String) {
        #expect(Interruption.read(heard, over: saying) == .yours)
        #expect(Interruption.read(heard, over: "") == .yours)
    }

    @Test("Stop is quiet, with nothing to answer", arguments: ["Stop", "stop talking", "Hang on.", "That\u{2019}s enough", "Never mind"])
    func hush(_ heard: String) {
        #expect(Interruption.read(heard, over: saying) == .hush)
    }

    @Test("Saying stop itself doesn't make it stop")
    func ownStop() {
        #expect(Interruption.read("stop", over: "The bus won't stop at Mill Lane.") == .carryOn)
    }

    @Test("Its words at the front are taken off yours")
    func front() {
        #expect(Interruption.yours("swimming is at half actually what about Thursday", over: saying) == "actually what about Thursday")
        #expect(Interruption.yours("is it on Thursday", over: saying) == "is it on Thursday")
        #expect(Interruption.read("swimming is at half actually what about Thursday", over: saying) == .yours)
    }

    @Test("What you add while it thinks goes with what you asked")
    func joined() {
        #expect(Interruption.joined("What's on Friday", "and Saturday too") == "What's on Friday and Saturday too")
        #expect(Interruption.joined("", " hello ") == "hello")
    }
}
