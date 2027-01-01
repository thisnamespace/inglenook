import Testing
@testable import InglenookCore

@Suite("Asking for a document")
struct DocumentRequestTests {
    @Test("The kind and what it is of are read", arguments: [
        ("make a PDF of this", DocumentRequest.Kind.pdf, DocumentRequest.Scope.lastAnswer),
        ("Save that as a Word document.", .word, .lastAnswer),
        ("make an MD file with everything we\u{2019}ve found", .markdown, .conversation),
        ("put this conversation in a document", .pdf, .conversation),
        ("Can you turn it into a docx, please?", .word, .lastAnswer),
        ("Please export our chat as markdown", .markdown, .conversation),
        ("give me a pdf of all of that", .pdf, .conversation),
        ("make a PDF", .pdf, .lastAnswer),
        ("save this as Word", .word, .lastAnswer)
    ])
    func readsTheKindAndWhatItIsOf(said: String, kind: DocumentRequest.Kind, scope: DocumentRequest.Scope) {
        #expect(DocumentRequest.read(said) == DocumentRequest(kind: kind, scope: scope))
    }

    @Test("A new piece of writing goes on to the AI", arguments: [
        "make a PDF about volcanoes", "create a document about our holiday in Wales", "make me a Word document of flapjack recipes",
        "write a document about this", "make a new document", "put dentist on Friday in a document", "put this on the shopping list",
        "save that file to Sam's list", "make a PDF of Ella's week"
    ])
    func aNewPieceOfWritingIsNotOne(said: String) {
        #expect(DocumentRequest.read(said) == nil)
    }

    @Test("A question about files isn't a request", arguments: [
        "what is a PDF", "add a file", "open the file", "how do I make a PDF?", "save this", "make it shorter", "turn it on"
    ])
    func questionsAboutFilesAreNotOne(said: String) {
        #expect(DocumentRequest.read(said) == nil)
    }
}
