import SwiftUI
import InglenookCore

// An everyday answer on screen: paragraphs, headings, lists, a table that scrolls sideways and code with Copy
// (`AnswerText`), the pages it drew on, and what a long press on any answer offers. VoiceOver reads it a piece at a
// time. Each piece's label is on a wrapper and not on its selectable text, for the reason given in `AskView.turn`.

struct AnswerView: View {
    let text: String
    /// What VoiceOver hears before the first piece, such as "Inglenook answered, by Claude (Anthropic)".
    var spoken: String?

    @Environment(\.dynamicTypeSize) private var typeSize
    /// A long cell of a table wraps at this width, and a short one is as wide as its words.
    @ScaledMetric(relativeTo: .body) private var cellWidth: CGFloat = 200

    var body: some View {
        let blocks = AnswerText.parse(text)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                piece(block, lead: index == 0 ? spoken.map { "\($0): " } ?? "" : "")
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder private func piece(_ block: AnswerBlock, lead: String) -> some View {
        switch block {
        case .paragraph(let spans):
            words(spans)
                .modifier(Spoken(label: lead + AnswerText.words(spans), links: spans))
        case .heading(let level, let spans):
            words(spans)
                .font(level <= 2 ? .headline : .subheadline.weight(.semibold))
                .modifier(Spoken(label: lead + AnswerText.words(spans), links: spans, isHeader: true))
        case .quote(let spans):
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2).fill(Brand.inkMuted).frame(width: 3)
                words(spans)
            }
            .fixedSize(horizontal: false, vertical: true)
            .modifier(Spoken(label: lead + "Quote: " + AnswerText.words(spans), links: spans))
        case .list(let items):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    let marker = item.number.map { "\($0)." } ?? "\u{2022}"
                    let number: String = item.number.map { "\($0). " } ?? ""
                    let said: String = (index == 0 ? lead : "") + number + AnswerText.words(item.spans)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(marker)
                        words(item.spans)
                    }
                    .padding(.leading, CGFloat(item.depth) * 16)
                    .modifier(Spoken(label: said, links: item.spans))
                }
            }
        case .table(let header, let rows):
            ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                    GridRow {
                        ForEach(Array(header.enumerated()), id: \.offset) { cell($0.element).fontWeight(.semibold) }
                    }
                    Divider()
                    ForEach(Array(rows.enumerated()), id: \.offset) { row in
                        GridRow {
                            ForEach(Array(row.element.enumerated()), id: \.offset) { cell($0.element) }
                        }
                    }
                }
                .padding(.bottom, 4)
            }
            .modifier(Spoken(label: lead + Self.said(header: header, rows: rows), links: (header + rows.flatMap { $0 }).flatMap { $0 }))
            Button("Copy table", systemImage: "doc.on.doc") { Clipboard.copy(AnswerText.tableText(header: header, rows: rows)) }
                .font(.footnote)
                .buttonStyle(.borderless)
                .frame(minHeight: 44)
        case .code(let code):
            VStack(alignment: .leading, spacing: 4) {
                ScrollView(.horizontal) {
                    Text(code)
                        .font(.callout.monospaced())
                        .fixedSize()
                }
                .modifier(Spoken(label: lead + "Code: " + code, links: []))
                Button("Copy code", systemImage: "doc.on.doc") { Clipboard.copy(code) }
                    .font(.footnote)
                    .buttonStyle(.borderless)
                    .frame(minHeight: 44)
            }
        }
    }

    @ViewBuilder private func cell(_ spans: [AnswerSpan]) -> some View {
        if AnswerText.words(spans).count > 24 {
            words(spans).frame(width: cellWidth, alignment: .leading)
        } else {
            words(spans)
        }
    }

    private func words(_ spans: [AnswerSpan]) -> some View {
        Text(Self.styled(spans, keepsAddressesWhole: typeSize.isAccessibilitySize))
            .fixedSize(horizontal: false, vertical: true)
    }

    private static func styled(_ spans: [AnswerSpan], keepsAddressesWhole: Bool) -> AttributedString {
        var all = AttributedString()
        for span in spans {
            var piece = AttributedString(keepsAddressesWhole ? span.text.addressesKeptWhole : span.text)
            var intent: InlinePresentationIntent = []
            if span.isBold { intent.insert(.stronglyEmphasized) }
            if span.isItalic { intent.insert(.emphasized) }
            if span.isCode { intent.insert(.code) }
            if !intent.isEmpty { piece.inlinePresentationIntent = intent }
            if let link = span.link, let url = URL(string: link) {
                piece.link = url
                piece.underlineStyle = Text.LineStyle.single
            }
            all.append(piece)
        }
        return all
    }

    /// A table as VoiceOver reads it: each row with its columns' names.
    private static func said(header: [[AnswerSpan]], rows: [[[AnswerSpan]]]) -> String {
        let names = header.map { AnswerText.words($0) }
        let said = rows.map { row in
            row.enumerated().map { index, cell in
                let name = index < names.count ? names[index] + ": " : ""
                return name + AnswerText.words(cell)
            }.joined(separator: ", ")
        }
        return "Table. " + said.joined(separator: ". ")
    }

    /// One piece of an answer as one thing for VoiceOver, with its links as actions.
    private struct Spoken: ViewModifier {
        let label: String
        let links: [AnswerSpan]
        var isHeader = false
        @Environment(\.openURL) private var openURL

        func body(content: Content) -> some View {
            VStack(alignment: .leading) { content }
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(isHeader ? [.isStaticText, .isHeader] : .isStaticText)
                .accessibilityLabel(label)
                .accessibilityActions {
                    ForEach(Array(links.enumerated()), id: \.offset) { item in
                        if let link = item.element.link, let url = URL(string: link) {
                            Button("Open \(item.element.text)") { openURL(url) }
                        }
                    }
                }
        }
    }
}

/// The pages an everyday answer drew on, and the offer of web search where it could have used it.
struct EverydaySourceRows: View {
    let turn: EverydayTurn
    /// Web search is offered only under the last answer.
    let isLatest: Bool
    @State private var showsAll = false

    var body: some View {
        if !turn.sources.isEmpty {
            Text("Sources")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Brand.inkMuted)
                .accessibilityAddTraits(.isHeader)
            ForEach(showsAll ? turn.sources : Array(turn.sources.prefix(EverydayTurn.shownSources))) { source in
                if let url = URL(string: source.url) {
                    Link(destination: url) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(source.title)
                            Text(source.site)
                                .font(.footnote)
                                .foregroundStyle(Brand.inkMuted)
                        }
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityHint("Opens in your browser")
                }
            }
            if !showsAll, turn.sources.count > EverydayTurn.shownSources {
                Button("All sources") { showsAll = true }
            }
        }
        if turn.offersWebSearch, isLatest {
            Text(EverydayWords.webOff)
                .font(.footnote)
                .foregroundStyle(Brand.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            // Switched on there, where what is sent is said first.
            NavigationLink(EverydayWords.switchOnWeb) { WebSearchSettingsView() }
        }
    }
}

/// A long press on an answer: copy it, share it, save it as a file or a note, hear it or ask again.
struct AnswerMenu: ViewModifier {
    @Environment(AppModel.self) private var model
    let exchange: AppModel.Exchange
    let reply: String
    @State private var file: AnswerFile?
    @State private var kind = AnswerFileKind.pdf
    @State private var fileName = ""
    @State private var isSaving = false
    @State private var isMaking = false
    @State private var failure: String?

    func body(content: Content) -> some View {
        content.contextMenu {
            Button("Copy", systemImage: "doc.on.doc") { Clipboard.copy(reply) }
            ShareLink(item: reply) { Label("Share", systemImage: "square.and.arrow.up") }
            Button("Save as PDF", systemImage: "doc.richtext") { save(.pdf) }
            Button("Save as Word", systemImage: "doc.text") { save(.word) }
            Button("Make a document", systemImage: "doc.badge.plus") { isMaking = true }
            // Notes is on the share sheet, with the question as the note's name.
            ShareLink(item: reply, subject: Text(ConversationTitle.of(exchange.question))) {
                Label("Save as a note", systemImage: "note.text")
            }
            if model.mayTryAgain(exchange) {
                Button("Try again", systemImage: "arrow.clockwise") { model.tryAgain(exchange) }
            }
            Button("Read aloud", systemImage: "speaker.wave.2") {
                AnswerSpeaker.shared.speak(AnswerText.plain(reply), voice: model.vault.voice, plainly: true)
            }
        }
        .fileExporter(isPresented: $isSaving, document: file, contentType: kind.type, defaultFilename: fileName) { outcome in
            file = nil
            if case .failure(let error) = outcome { failure = error.localizedDescription }
        }
        .sheet(isPresented: $isMaking) {
            MakeDocumentView(answer: reply, question: ConversationTitle.of(exchange.question))
                .environment(model)
                .talksInFront()
        }
        .alert("It wasn't saved", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") {}
        } message: {
            Text(failure ?? "")
        }
    }

    private func save(_ kind: AnswerFileKind) {
        let document = AnswerDocument(answer: reply, question: ConversationTitle.of(exchange.question))
        guard let data = kind.data(document) else {
            failure = "Inglenook couldn't make the pages. Try Save as Word."
            return
        }
        self.kind = kind
        file = AnswerFile(data: data)
        fileName = document.fileName
        isSaving = true
    }
}
