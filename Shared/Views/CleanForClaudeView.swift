import InglenookCore
import SwiftUI

/// Clean for Claude (Michael, 26 Dec 2026): text the person pastes, or shared to Capture, with names,
/// contact details and the like swapped for labels on this device. They read the result, then copy
/// or share it themselves, and paste the answer here to have the real words put back.
struct CleanForClaudeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var result: Result?
    @State private var working = false
    @State private var error: String?
    @State private var copied: String?
    @State private var answer: String?
    @State private var sharing = false

    private struct Result {
        let clean: CloudShielded
        let leftOut: Int
    }

    init(text: String = "") { _text = State(initialValue: text) }

    private var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                if let result {
                    cleaned(result)
                } else {
                    entry
                }
                if let error {
                    Section { NoticeRow(error, kind: .problem) }
                    .lookRows()
                }
            }
            .lookPage()
            .navigationTitle("Clean for Claude")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(result == nil ? "Cancel" : "Done") { dismiss() } }
                if result == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        if working {
                            ProgressView().accessibilityLabel("Cleaning")
                        } else {
                            Button("Clean") { Task { await clean() } }.disabled(isEmpty)
                        }
                    }
                }
            }
            #if os(iOS)
            .sheet(isPresented: $sharing) {
                if let result {
                    HandoverShareSheet(text: result.clean.words.question) { destination in
                        sharing = false
                        if let destination { model.recordCleaned(result.clean, to: destination) }
                    }
                    .presentationDetents([.medium, .large])
                }
            }
            #endif
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 480)
        #endif
    }

    private var entry: some View {
        Section {
            TextEditor(text: $text)
                .frame(minHeight: 200)
                .accessibilityLabel("Text to clean")
            PasteButton(payloadType: String.self) { strings in
                Task { @MainActor in text = strings.joined(separator: "\n") }
            }
        } footer: {
            FooterText("Paste a message, an email or notes. Inglenook swaps names, contact details and the like for labels on this device. Nothing is sent, and the text isn't kept.")
        }
        .lookRows()
    }

    @ViewBuilder private func cleaned(_ result: Result) -> some View {
        Section {
            Text(result.clean.words.question).font(.callout)
        } header: {
            SectionHeader("Cleaned text")
        } footer: {
            FooterText("Read it before you share it. Inglenook can miss a detail it doesn't know. Settings, Brain, What is taken out holds the list, with room for words of your own.")
        }
        .lookRows()
        let swaps = shown(result.clean)
        if !swaps.isEmpty || result.leftOut > 0 {
            Section {
                ForEach(swaps, id: \.label) { ValueRow($0.label, value: $0.words) }
                if result.leftOut > 0 { NoticeRow(SecurityCodes.why(result.leftOut)) }
            } header: {
                SectionHeader("What was swapped")
            }
            .lookRows()
        }
        Section {
            Button("Copy the cleaned text") {
                Self.copy(result.clean.words.question)
                model.recordCleaned(result.clean, to: "Copied to the clipboard")
                copied = "Copied."
            }
            #if os(iOS)
            Button("Share to the Claude app") { sharing = true }
            #endif
            Button("Ask Inglenook instead") {
                IntentInbox.shared.pendingAsk = HandedAsk(text, for: .ask)
                dismiss()
            }
            if let copied { NoticeRow(copied, kind: .done) }
        } footer: {
            FooterText("The Sent log notes that it was copied or shared, never the text.")
        }
        .lookRows()
        Section {
            PasteButton(payloadType: String.self) { strings in
                Task { @MainActor in answer = model.restoredFromClaude(strings.joined(separator: "\n"), result.clean) }
            }
            if let answer {
                Text(answer).textSelection(.enabled)
                Button("Copy the answer") { Self.copy(answer) }
            }
        } header: {
            SectionHeader("Claude's answer")
        } footer: {
            FooterText("Paste it here to have the names and details put back, on this device. The labels are forgotten when this closes or Inglenook locks.")
        }
        .lookRows()
    }

    /// The labels that are in the cleaned text, in the order they come.
    private func shown(_ clean: CloudShielded) -> [(label: String, words: String)] {
        let text = clean.words.question
        return clean.labels.compactMap { label, words in text.range(of: label).map { (label, words, $0.lowerBound) } }
            .sorted { $0.2 < $1.2 }
            .map { (label: $0.0, words: $0.1) }
    }

    private func clean() async {
        working = true
        error = nil
        defer { working = false }
        do {
            let made = try await model.cleanedForClaude(text)
            result = Result(clean: made.clean, leftOut: made.leftOut)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private static func copy(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}
