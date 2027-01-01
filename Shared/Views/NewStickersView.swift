import InglenookCore
import SwiftUI

/// Settings, Chore stars, New stickers: a grown-up asks Claude to draw one the pack hasn't got. The exact
/// words that will go are on the screen first, and only they go. The drawing is looked at here, by the
/// grown-up, and kept only by Use it.
struct NewStickersView: View {
    @Environment(AppModel.self) private var model
    @State private var typed = ""
    @State private var drawing: StickerDrawing?
    /// What the drawing on screen was asked for.
    @State private var askedFor = ""
    @State private var idea: String?
    @State private var problem: String?
    @State private var done: String?
    @State private var working = false
    @State private var watch = AwayWatch()

    private var on: Bool { model.vault.isOn(.newStickers) }
    private var hasKey: Bool { !model.vault.lacksKey(for: .newStickers) }
    private var isFull: Bool { model.vault.stickers.drawn.count >= DrawnSticker.most }

    var body: some View {
        Form {
            Section {
                Toggle("Ask Claude for new stickers", isOn: Binding(
                    get: { on },
                    set: { on in Task { await model.setGrant(Grant(access: on ? .read : .off), for: .newStickers) } }))
                    .disabled(!hasKey)
                if !hasKey { NeedsClaudeKeyRows() }
                ForEach(ConnectorManifest.manifest(for: .newStickers).hosts, id: \.self) { AddressRow("Goes to", address: $0) }
            } footer: {
                FooterText("Off until you switch it on. It sends a few words, such as \u{201C}a purple dragon\u{201D}, to Claude on your own key, which charges you for each one. Drawing instructions go with them, the same every time. Nothing about your child or their chores goes. Each is in the Sent log.")
            }
            .lookRows()

            if on {
                if isFull {
                    Section { NoticeRow("That's \(DrawnSticker.most) stickers, the most kept. Delete one below to add another.") }.lookRows()
                } else {
                    ask
                }
                if let drawing { look(at: drawing) }
            }
            kept
        }
        .waitsWith(watch)
        .pushedTitle("New stickers")
        .lookPage()
    }

    private var ask: some View {
        let words = model.vault.stickerWords(typed)
        return Section {
            // Typing again puts away what was said about the last words.
            TextField("Such as a purple dragon", text: Binding(get: { typed }, set: { words in
                typed = words
                forgetNotes()
            }), axis: .vertical)
                .accessibilityLabel("What to draw")
            switch words {
            case .success(let words):
                VStack(alignment: .leading, spacing: 2) {
                    Text("Only these words go").font(.footnote).foregroundStyle(Brand.inkMuted)
                    Text("\u{201C}\(words)\u{201D}").fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            case .failure(.empty):
                EmptyView()
            case .failure(let refusal):
                NoticeRow(refusal.message, kind: .warning)
                if case .character(let instead) = refusal { use(instead) }
            }
            if let idea {
                NoticeRow("Claude won't draw that one. It suggests one of its own.")
                use(idea)
            }
            if let problem { NoticeRow(problem, kind: .problem) }
            if let done { NoticeRow(done, kind: .done) }
            Button(working ? "Drawing" : "Ask Claude") { send() }
                .disabled(working || (try? words.get()) == nil)
        } header: {
            SectionHeader("What to draw")
        } footer: {
            FooterText("No name, age, place or reason, and no characters from films, TV or games.")
        }
        .lookRows()
    }

    private func forgetNotes() {
        idea = nil
        problem = nil
        done = nil
    }

    /// Fills the words in. Nothing goes until Ask Claude is tapped.
    private func use(_ words: String) -> some View {
        Button("Use \u{201C}\(words)\u{201D}") {
            typed = words
            forgetNotes()
        }
    }

    private func look(at drawing: StickerDrawing) -> some View {
        Section {
            StickerDrawingView(drawing: drawing)
                .frame(maxWidth: 220)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isImage)
                .accessibilityLabel("The drawing of \(askedFor)")
            Button("Use it") { keep(drawing) }
            Button("Try again") { send() }
                .disabled(working || (try? model.vault.stickerWords(typed).get()) == nil)
            DangerButton("No thanks") { self.drawing = nil }
        } header: {
            SectionHeader("Look at it first")
        } footer: {
            FooterText("Nothing is kept until you tap Use it.")
        }
        .lookRows()
    }

    @ViewBuilder private var kept: some View {
        let drawn = model.vault.stickers.drawn
        if !drawn.isEmpty {
            Section {
                ForEach(drawn) { sticker in
                    HStack(spacing: 12) {
                        StickerDrawingView(drawing: sticker.drawing).frame(width: 52, height: 52)
                        Text(sticker.words).fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
                .onDelete { offsets in
                    let ids = offsets.map { drawn[$0].id }
                    model.setStickers { book in ids.forEach { book.deleteDrawing($0) } }
                }
            } header: {
                SectionHeader("Drawn for you")
            } footer: {
                FooterText("Swipe to delete one. Anywhere it was used is left blank.")
            }
            .lookRows()
        }
    }

    private func send() {
        guard case .success(let words) = model.vault.stickerWords(typed) else { return }
        working = true
        forgetNotes()
        Task {
            switch await model.drawSticker(words, for: watch) {
            case .drawing(let made):
                drawing = made
                askedFor = words
            case .instead(let own):
                drawing = nil
                idea = own
            case .problem(let words):
                problem = words
            case nil: break
            }
            working = false
        }
    }

    private func keep(_ made: StickerDrawing) {
        model.setStickers { $0.keep(DrawnSticker(words: askedFor, drawing: made, at: Date())) }
        drawing = nil
        typed = ""
        done = "Kept. Children can pick it now."
    }
}

/// A sticker drawn while the grown-up was away. Nobody can pick it until they have looked and tapped Use it.
struct AwayStickerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let drawing: StickerDrawing
    let words: String
    let resultID: AwayResult.ID

    var body: some View {
        let isFull = model.vault.stickers.drawn.count >= DrawnSticker.most
        NavigationStack {
            Form {
                Section {
                    StickerDrawingView(drawing: drawing)
                        .frame(maxWidth: 220)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .accessibilityElement(children: .ignore)
                        .accessibilityAddTraits(.isImage)
                        .accessibilityLabel("The drawing of \(words)")
                    Text(words).fixedSize(horizontal: false, vertical: true)
                    if isFull { NoticeRow("That's \(DrawnSticker.most) stickers, the most kept. Delete one in New stickers first.", kind: .warning) }
                    Button("Use it") {
                        model.setStickers { $0.keep(DrawnSticker(words: words, drawing: drawing, at: Date())) }
                        close()
                    }
                    .disabled(isFull)
                    .accessibilityIdentifier("away-use-sticker")
                    DangerButton("No thanks") { close() }
                } footer: {
                    FooterText("Nothing is kept until you tap Use it.")
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle("A new sticker")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(.close)
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 480)
        #endif
    }

    private func close() {
        model.putAwayResult(resultID)
        dismiss()
    }
}
