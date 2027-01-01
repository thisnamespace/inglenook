import Foundation
import Testing
@testable import InglenookCore

@Suite("A conversation as a document")
struct ConversationDocumentTests {
    private func turn(_ question: String = "How do I make pancakes?", _ reply: String = "Whisk and fry.",
                      claude: Bool = true, health: Bool = false, waiting: Bool = false, file: Bool = false) -> ConversationDocument.Turn {
        ConversationDocument.Turn(question: question, reply: reply, isEverydayClaude: claude, sawHealth: health,
                                  isWaiting: waiting, hasFile: file)
    }

    @Test("Each question is a heading with its answer under it, and its sources")
    func gathersQuestionsAsHeadings() throws {
        var first = turn("How do I make pancakes?", "# Batter\n\nWhisk.\n\n```\n# not a heading\n```")
        first.sources = [try #require(AnswerSource(url: "https://example.com/pancakes", title: "Easy [pancakes]"))]
        let gathered = ConversationDocument.gathered(turns: [first, turn("And\nwaffles?", "Use an iron.")])
        #expect(gathered.title == ConversationTitle.of("How do I make pancakes?"))
        #expect(gathered.text == """
        ## How do I make pancakes?

        ### Batter

        Whisk.

        ```
        # not a heading
        ```

        Sources: [Easy pancakes](https://example.com/pancakes)

        ## And waffles?

        Use an iron.
        """)
        #expect(!gathered.leftOutHealth)
    }

    @Test("Health figures and changes still waiting are left out, and it says so")
    func leavesOutHealthAndSaysSo() {
        let gathered = ConversationDocument.gathered(turns: [turn(), turn("Steps?", "9,000 steps.", health: true),
                                                             turn("Add it", "On a card.", waiting: true)])
        #expect(gathered.leftOutHealth)
        #expect(!gathered.text.contains("9,000"))
        #expect(!gathered.text.contains("card"))
        #expect(ConversationDocument.madeHere(.pdf, scope: .conversation, sent: false, leftOutHealth: true)
                == "I've put this conversation together as a PDF on this device. Nothing was sent. Answers with your health figures are left out.")
        #expect(!ConversationDocument.madeHere(.word, scope: .conversation, sent: true, leftOutHealth: false).contains("Nothing was sent"))
        #expect(ConversationDocument.gathered(turns: [turn(health: true)]).isEmpty)
    }

    @Test("Only an everyday conversation with Claude may be written up")
    func onlyAnEverydayClaudeConversationMayBeWrittenUp() {
        func may(_ turns: [ConversationDocument.Turn], claudeNow: Bool = true, history: Int = 2, leftOut: Bool = false) -> Bool {
            ConversationDocument.mayBeWrittenUp(turns, claudeNow: claudeNow, history: history, leftOut: leftOut)
        }
        #expect(may([turn()]))
        #expect(!may([]))
        #expect(!may([turn(), turn(claude: false)]))
        #expect(!may([turn(health: true)]))
        #expect(!may([turn(waiting: true)]))
        #expect(!may([turn(file: true)]))
        #expect(!may([turn()], claudeNow: false))
        #expect(!may([turn()], leftOut: true))
        #expect(!may([turn()], history: EverydayRequest.maxHistoryTurns + 1))
    }

    @Test("Amounts of money are seen", arguments: [("It was £12.50", true), ("40 pounds a month", true), ("45p each", true),
                                                   ("Bake for 20 minutes", false)])
    func amounts(text: String, says: Bool) {
        #expect(ConversationDocument.saysAmounts(text) == says)
    }

    @Test("A title can't make a file's name that reaches another folder")
    func aFileNameIsSafe() {
        let title = ConversationDocument.gathered(turns: [turn("../../What's 1/2?")]).title
        let name = AnswerDocument(title: title, text: "Half.").fileName
        #expect(!name.contains("/"))
        #expect(!name.contains("."))
    }
}
