import Testing
@testable import InglenookCore

/// Answer 109: pasted words in Ask go like a capture. Invented words only (rule 7).
@Suite("Paste guess")
struct PasteGuessTests {
    @Test func aLetterOrAWordAtATimeIsTyping() {
        #expect(!PasteGuess.looksPasted(from: "", to: "W"))
        #expect(!PasteGuess.looksPasted(from: "What's on", to: "What's on "))
        // A suggestion from the keyboard puts in a word and a space.
        #expect(!PasteGuess.looksPasted(from: "Is the vet on ", to: "Is the vet on Saturday "))
        // Autocorrect swaps one word.
        #expect(!PasteGuess.looksPasted(from: "Is the vet on Saturdya", to: "Is the vet on Saturday"))
        #expect(!PasteGuess.looksPasted(from: "Buy a heater under £80", to: "Buy a heater under £8"))
    }

    @Test func severalWordsAtOnceArePasted() {
        #expect(PasteGuess.looksPasted(from: "", to: "Your order of £42.50 has shipped"))
        #expect(PasteGuess.looksPasted(from: "What does this mean: ", to: "What does this mean: Balance due £120 by Friday"))
        // Into the middle of what was typed.
        #expect(PasteGuess.looksPasted(from: "Is  cheaper?", to: "Is the Kestrel heater at £64 cheaper?"))
    }

    @Test func theInsertionIsWhatChanged() {
        #expect(PasteGuess.insertion(from: "ab", to: "aXYb") == "XY")
        #expect(PasteGuess.insertion(from: "same", to: "same") == "")
        #expect(PasteGuess.insertion(from: "aaa", to: "aaaa") == "a")
    }
}
