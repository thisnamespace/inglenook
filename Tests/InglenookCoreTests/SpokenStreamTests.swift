import Testing
@testable import InglenookCore

struct SpokenStreamTests {
    @Test func eachPieceIsSaidOnceAndInOrder() {
        var stream = SpokenStream()
        let nothing = stream.next()
        #expect(nothing == nil)
        stream.add("Swimming is at five.")
        let first = stream.next()
        #expect(first == "Swimming is at five.")
        // Still being said, so two more sentences wait and go together.
        stream.add("Swimming is at five. Football is at six.")
        stream.add("Swimming is at five. Football is at six. Then tea.")
        let early = stream.next()
        #expect(early == nil)
        stream.pieceSaid()
        let second = stream.next()
        #expect(second == "Football is at six. Then tea.")
        stream.finish("Swimming is at five. Football is at six. Then tea.")
        stream.pieceSaid()
        let last = stream.next()
        #expect(last == nil && stream.isOver)
    }

    @Test func theVoicesClosingWordsComeLast() {
        var stream = SpokenStream()
        stream.add("All done by six.")
        _ = stream.next()
        stream.finish("All done by six.", closing: " Lovely.")
        stream.pieceSaid()
        let last = stream.next()
        #expect(last == "Lovely.")
    }

    @Test func anAnswerThatChangedIsSaidWhole() {
        var stream = SpokenStream()
        stream.add("Tuesday is free.")
        _ = stream.next()
        stream.finish("That change wasn't made. The reason is below.")
        stream.pieceSaid()
        let last = stream.next()
        #expect(last == "That change wasn't made. The reason is below.")
        stream.pieceSaid()
        #expect(stream.isOver)
    }
}
