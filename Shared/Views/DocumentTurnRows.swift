import InglenookCore
import SwiftUI

/// The card under a turn that made a document: its title and kind, then Open, Save and Share. Nothing of it is sent, and
/// Inglenook keeps no copy.
struct DocumentTurnRows: View {
    @Environment(AppModel.self) private var model
    let turn: DocumentTurn
    @State private var isOpen = false
    @State private var file: AnswerFile?
    @State private var isSaving = false
    @State private var saved: String?
    @State private var problem: String?

    var body: some View {
        Label {
            VStack(alignment: .leading) {
                Text(turn.document.title)
                    .font(.headline)
                Text(turn.kind.name)
                    .foregroundStyle(Brand.inkMuted)
            }
        } icon: {
            Image(systemName: turn.kind.symbol)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("document-card")
        if turn.holdsAmounts && model.moneyIsLocked {
            NoticeRow(ConversationDocument.moneyLocked, kind: .warning)
        } else {
            Button("Open", systemImage: "doc.text.magnifyingglass") { isOpen = true }
                .accessibilityIdentifier("document-card-open")
                .sheet(isPresented: $isOpen) {
                    MakeDocumentView(document: turn.document, kind: turn.kind, holdsAmounts: turn.holdsAmounts)
                        .environment(model)
                        .talksInFront()
                }
            Button("Save", systemImage: "square.and.arrow.down") { save() }
                .accessibilityIdentifier("document-card-save")
                .fileExporter(isPresented: $isSaving, document: file, contentType: turn.kind.type, defaultFilename: turn.document.fileName) { outcome in
                    file = nil
                    switch outcome {
                    case .success: saved = "Saved."
                    case .failure(let error): problem = error.localizedDescription
                    }
                }
            ShareLink(item: SharedDocument(document: turn.document, kind: turn.kind), preview: SharePreview(turn.document.title)) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            .accessibilityIdentifier("document-card-share")
            if let saved { NoticeRow(saved, kind: .done) }
            if let problem { NoticeRow(problem, kind: .problem) }
        }
    }

    private func save() {
        saved = nil
        problem = nil
        guard let data = turn.kind.data(turn.document) else { return problem = "Inglenook couldn't make the pages. Open it and try Save as Word." }
        file = AnswerFile(data: data)
        isSaving = true
    }
}
