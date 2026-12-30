import Testing
@testable import InglenookCore

struct DictatedTextTests {
    @Test func whatIsHeardFollowsWhatWasTyped() {
        var text = DictatedText(before: "Add swimming")
        let first = text.heard("on Tuesday")
        #expect(first == "Add swimming on Tuesday")
        // Each result holds everything heard so far, so it replaces the last one.
        let second = text.heard("on Tuesday at five")
        #expect(second == "Add swimming on Tuesday at five")
    }

    @Test func anEmptyBoxOrASpaceNeedsNoSpaceAdded() {
        var empty = DictatedText(before: "")
        let words = empty.heard(" What's on today? ")
        #expect(words == "What's on today?")
        var spaced = DictatedText(before: "For Sam: ")
        let after = spaced.heard("swimming kit")
        #expect(after == "For Sam: swimming kit")
    }

    @Test func nothingHeardLeavesWhatWasTyped() {
        var text = DictatedText(before: "Add swimming")
        let words = text.heard("  ")
        #expect(words == "Add swimming")
    }

    @Test func typingOverItIsNoticed() {
        var text = DictatedText(before: "")
        _ = text.heard("Add the vet")
        #expect(!text.wasChanged(to: "Add the vet"))
        #expect(text.wasChanged(to: "Add the vet for Percy"))
        // Sent: the box is empty again.
        #expect(text.wasChanged(to: ""))
    }
}
