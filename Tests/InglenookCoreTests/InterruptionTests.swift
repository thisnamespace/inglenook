import Testing
@testable import InglenookCore

@Suite("Talking over Inglenook")
struct InterruptionTests {
    private let saying = "Swimming is at half past four on Tuesday, and Percy needs her kit."

    @Test("Its own voice in the microphone never stops it", arguments: [
        "swimming is at half past four", "half past four on Tuesday and Percy", "Percy needs her kit", "", "four",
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

    @Test("Its own words are taken out of yours, wherever they are")
    func kept() {
        #expect(Interruption.kept("swimming is at half actually what about Thursday", over: saying) == "actually what about Thursday")
        #expect(Interruption.kept("and what about Saturday Percy needs her kit", over: saying) == "and what about Saturday")
        #expect(Interruption.kept("is it raining Thursday", over: saying) == "is it raining Thursday")
        #expect(Interruption.kept("swimming is at half past four", over: saying) == "")
        #expect(Interruption.kept("mm", over: saying) == "")
    }

    @Test("Several things said meanwhile go as one, each once")
    func queue() {
        let heard = "what about Saturday and Sunday too"
        #expect(Interruption.count("what about Saturday") == 3)
        #expect(Interruption.after(3, in: heard) == "and Sunday too")
        #expect(Interruption.after(9, in: heard) == "")
        #expect(Interruption.joined(["what about Saturday", "", " and Sunday too "]) == "what about Saturday and Sunday too")
        #expect(Interruption.joined([]) == "")
    }
}
