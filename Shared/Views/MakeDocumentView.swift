import InglenookCore
import SwiftUI

/// Make a document, from an answer or a conversation: a title and the words to go over first, then a PDF, a Word file,
/// a Markdown file or plain words to share. It is made on the device, nothing is sent and Inglenook keeps no copy. What is typed isn't kept across a lock
/// either, since an answer can quote a calendar or a reminder (rule 6).
struct MakeDocumentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var text: String
    @State private var shows = Shows.words
    @State private var file: AnswerFile?
    @State private var kind = AnswerFileKind.pdf
    @State private var isSaving = false
    @State private var saved: String?
    @State private var problem: String?
    private let asked: AnswerFileKind
    private let holdsAmounts: Bool

    private enum Shows: String, CaseIterable, Identifiable {
        case words = "Edit", page = "Look"
        var id: String { rawValue }
    }

    init(answer: String, question: String) {
        let draft = AnswerDocument.draft(answer: answer, question: question)
        _title = State(initialValue: draft.title)
        _text = State(initialValue: draft.text)
        asked = .pdf
        holdsAmounts = false
    }

    /// One made in the conversation, with the kind that was asked for first.
    init(document: AnswerDocument, kind: AnswerFileKind, holdsAmounts: Bool) {
        _title = State(initialValue: document.title)
        _text = State(initialValue: document.text)
        asked = kind
        self.holdsAmounts = holdsAmounts
    }

    /// The kind asked for, then the others.
    private var kinds: [AnswerFileKind] { [asked] + AnswerFileKind.allCases.filter { $0 != asked } }

    private var document: AnswerDocument { AnswerDocument(title: title, text: text) }
    private var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        // With the family's money in it, it is covered if money locks while it is up.
        if holdsAmounts {
            page.coversMoney(fromTheStart: false)
        } else {
            page
        }
    }

    private var page: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Show", selection: $shows) {
                        ForEach(Shows.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    if shows == .words {
                        TextField("Title", text: $title, axis: .vertical)
                            .font(.headline)
                            .accessibilityIdentifier("document-title")
                        TextField("What it says", text: $text, axis: .vertical)
                            .lineLimit(8...)
                            .accessibilityLabel("What it says")
                            .accessibilityIdentifier("document-text")
                    } else {
                        Text(document.title)
                            .font(.title2.weight(.bold))
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        AnswerView(text: text)
                    }
                } footer: {
                    if shows == .words { FooterText("Start a line with # for a heading, or - for a list.") }
                }
                .lookRows()
                Section {
                    ForEach(kinds, id: \.self) { kind in
                        Button("Save as \(kind == .word ? "Word" : kind == .pdf ? "PDF" : "Markdown")", systemImage: kind.symbol) { save(kind) }
                            .accessibilityIdentifier("document-\(kind == .word ? "word" : kind == .pdf ? "pdf" : "markdown")")
                    }
                    ShareLink(item: SharedDocument(document: document, kind: asked), preview: SharePreview(document.title)) {
                        Label("Share as a file", systemImage: "square.and.arrow.up.on.square")
                    }
                    .accessibilityIdentifier("document-share")
                    ShareLink(item: title + "\n\n" + text) { Label("Share the words", systemImage: "square.and.arrow.up") }
                    if let saved { NoticeRow(saved, kind: .done) }
                    if let problem { NoticeRow(problem, kind: .problem) }
                } footer: {
                    FooterText("Made on this device. You choose where it goes, and Inglenook keeps no copy.")
                }
                .disabled(isEmpty)
                .lookRows()
            }
            .lookPage()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Make a document")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(askingAbout: title, text)
        }
        .fileExporter(isPresented: $isSaving, document: file, contentType: kind.type, defaultFilename: document.fileName) { outcome in
            file = nil
            switch outcome {
            case .success: saved = "Saved."
            case .failure(let error): problem = error.localizedDescription
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 560)
        #endif
    }

    private func save(_ kind: AnswerFileKind) {
        saved = nil
        problem = nil
        guard let data = kind.data(document) else { return problem = "Inglenook couldn't make the pages. Try Save as Word." }
        self.kind = kind
        file = AnswerFile(data: data)
        isSaving = true
    }
}
