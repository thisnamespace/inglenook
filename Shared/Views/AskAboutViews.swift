import InglenookCore
import SwiftUI

// Ask about this (1 Jan 2027): the row on a thing's own page, and the chip over the box that says what the next question is
// about and what this AI will be told of it, before anything is asked (`AppModel+AskAbout.swift`).

extension EnvironmentValues {
    /// True in the conversation and the sheets over it, where there is no need for another conversation on top.
    @Entry var isInConversation = false
}

/// Opens the conversation over this page with the thing in the chip. Nothing is asked until the person asks it.
struct AskAboutRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.isInConversation) private var isInConversation
    @Environment(\.dismiss) private var dismiss
    let subject: AskSubject
    /// For a page with nothing typed on it: opened from an answer, it goes back to the conversation under it. Any other has no
    /// row there, as going back would lose what was typed.
    var goesBack = false
    @State private var asking = false

    var body: some View {
        if model.offersAskAbout(subject.kind), goesBack || !isInConversation {
            Button {
                model.askSubject = subject
                if isInConversation { dismiss() } else { asking = true }
            } label: {
                Label(AskSubjectWords.row, systemImage: "bubble.left")
            }
            .accessibilityHint("Opens the conversation")
            .accessibilityIdentifier("ask-about-this")
            // On the button and not the page, which may have a sheet of its own.
            .sheet(isPresented: $asking, onDismiss: { model.askSubject = nil }) { AskSheet() }
        }
    }
}

/// The row in a card of its own, or nothing at all where it isn't offered.
struct AskAboutSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.isInConversation) private var isInConversation
    let subject: AskSubject

    var body: some View {
        if model.offersAskAbout(subject.kind), !isInConversation {
            Section { AskAboutRow(subject: subject) }
                .lookRows()
        }
    }
}

/// Over the words being typed: what they are about, a cross, and what this AI will be told.
struct AskAboutChip: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let held = model.askSubject {
            let subject = model.freshSubject(held), brain = model.brain(for: .ask).kind
            let standing = subject.standing(for: brain, policy: model.vault.policy)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .center, spacing: 8) {
                    Label(subject.label, systemImage: subject.kind.symbol)
                        .font(.subheadline.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityLabel("Asking about \(subject.label)")
                        .accessibilityIdentifier("ask-about-chip")
                    Button { model.askSubject = nil } label: {
                        AskRoundLabel { Image(systemName: "xmark") }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(AskSubjectWords.takeOff)
                    .accessibilityIdentifier("ask-about-off")
                }
                Text(AskSubjectWords.line(subject, standing, brain: brain, hasApple: model.canRun(.onDevice)))
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("ask-about-told")
                if standing == .hidden {
                    SourceSettingsLink(id: subject.item.source) {
                        Text(AskSubjectWords.change)
                            .font(.footnote.weight(.medium))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .underline()
                    .accessibilityIdentifier("ask-about-change")
                }
            }
            .foregroundStyle(Color.primary)
            // At the largest text these took the whole box, and Send was under the keyboard (2 Jan 2027).
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .padding(.leading, 18)
            .padding(.trailing, 6)
            .padding(.top, 8)
            // A picture goes to the lane that is told nothing of the family's, so the question can't be about both.
            .onChange(of: model.askFiles.hasUnsent, initial: true) { _, hasPicture in
                if hasPicture { model.askSubject = nil }
            }
        }
    }
}

/// Under a question nobody was told of: the way to change that, and Apple's AI on this device where it may be.
struct AskAboutTurnRows: View {
    @Environment(AppModel.self) private var model
    let exchange: AppModel.Exchange
    let disabled: Bool

    var body: some View {
        if let subject = model.subjectNotTold(in: exchange) {
            SourceSettingsLink(id: subject.item.source) { Text(AskSubjectWords.change) }
            if model.mayAskHere(about: subject, insteadOf: exchange.brain) {
                Button(AskSubjectWords.askHere) { model.answering { await model.retry(exchange, with: .onDevice) } }
                    .disabled(disabled)
                    .accessibilityIdentifier("ask-about-here")
            }
        }
    }
}
