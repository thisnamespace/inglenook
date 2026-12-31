import InglenookCore
import SwiftUI

// The two things a thread says about itself (Michael, 30 Dec 2026): that a reply started a new
// conversation, and that an old one could be several. See `AppModel+Threads.swift`.

/// At the top of a new conversation that a reply started: one quiet line, and the way back.
struct LeftBehindRows: View {
    @Environment(AppModel.self) private var model
    let left: AppModel.LeftBehind
    let thinking: Bool

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 2) {
                Text("This is a new conversation.")
                    .font(.footnote)
                    .foregroundStyle(Brand.inkMuted)
                if left.id != nil {
                    Button {
                        Task { await model.carryOnWithThatOne() }
                    } label: {
                        Text("Carry on with that one instead")
                            .font(.footnote.weight(.medium))
                            .multilineTextAlignment(.leading)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
                    .disabled(thinking)
                    .accessibilityHint("Asks this in the conversation you were in before")
                    .accessibilityIdentifier("carry-on-with-that-one")
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .bubbleRow()
        }
        .lookRows()
    }
}

/// Offered once: one long conversation as separate ones. Then what was made, with Undo.
struct SplitThreadRows: View {
    /// What was made, by name in the thread, to scroll to.
    static let done = "split-done"
    @Environment(AppModel.self) private var model

    var body: some View {
        if let done = model.splitDone {
            Section {
                Label("Split into \(done.parts) conversations. They are in Past conversations.", systemImage: "checkmark.circle")
                    .id(Self.done)
                Button("Undo") { model.joinConversations(done.whole) }
                    .accessibilityIdentifier("split-undo")
                Button("OK") { model.splitDone = nil }
            }
            .lookRows()
        } else if let offer = model.splitOffer {
            Section {
                Text("Split into separate conversations?").fontWeight(.semibold)
                Text("\(offer.id == nil ? "This conversation" : "One past conversation") has questions from \(offer.parts) different times. Everything in it is kept.")
                Button("Split it") { model.splitLongThread() }
                    .accessibilityIdentifier("split-thread")
                Button("Leave it as it is") { model.leaveLongThread() }
            }
            .lookRows()
        }
    }
}
