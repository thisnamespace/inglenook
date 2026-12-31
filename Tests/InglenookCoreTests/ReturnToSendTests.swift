import Testing
@testable import InglenookCore

@Suite("Return in Ask's box sends")
struct ReturnToSendTests {
    @Test(arguments: [("What can you do?", "What can you do?\n", "What can you do?"),
                      ("Is Sam free", "Is Sam\n free", "Is Sam free"),
                      ("Add swiming", "Add swimming\n", "Add swimming")])
    func returnSends(old: String, new: String, sent: String) {
        #expect(ReturnToSend.words(from: old, to: new) == sent)
    }

    @Test(arguments: [("", "Swimming on Tuesday\n"), ("Note: ", "Note: a long letter pasted in, ending in a new line\n"),
                      ("Sam", "Sam swims"), ("Sam\n", "Sam\n")])
    func otherChangesDont(old: String, new: String) {
        #expect(ReturnToSend.words(from: old, to: new) == nil)
    }
}
