import SwiftUI
import InglenookCore

// Asking from where you are (Michael, 24 Dec 2026: asking for something should not mean going to
// the Ask screen). Today, To do and the Board carry a bar at the foot. It opens the same
// conversation as the Ask tab in a sheet over the screen you are on, so the answer, and any change
// to confirm, appears there. Nothing new reaches a brain: it is `ConversationThread`, with the same
// consent sheet and the same rules.

/// The sentence under the thread that says where an answer comes from and what is sent.
@MainActor
enum AskFooter {
    static func text(_ model: AppModel) -> String {
        let brain = model.brain(for: .ask)
        if brain.kind == .onDevice {
            return "Answered on this device by Apple's model. Nothing is sent anywhere."
        }
        if brain.kind == .privateCloud {
            return "Answered by Apple's larger model on Private Cloud Compute. Your question and only the sources you've shared with cloud brains go to Apple's servers, which Apple says keep nothing. Every send is listed in Settings, Sent log."
        }
        let hosts = brain.hosts.joined(separator: ", ")
        let keeps = ConsentBook.keepsInBrief(brain.kind).map { " " + $0 } ?? ""
        return "Answered by \(brain.kind.name). Your question and only the sources you've shared with it are sent to \(hosts).\(keeps) Every send is listed in Settings, Sent log."
    }
}

/// Ask, over the screen you were on. The same thread as the Ask tab.
struct AskSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ConversationThread(question: Bindable(model).askDraft, footer: AskFooter.text(model))
                .navigationTitle("Ask")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("New conversation") { model.newConversation() }
                            .disabled(model.exchanges.isEmpty)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
                .cloudConsentSheet(for: .ask, model: model)
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
        #else
        .presentationDetents([.medium, .large])
        #endif
        // While this is up, the Ask tab leaves the consent sheet to it: one request, one sheet.
        .onAppear { model.askingOverAnotherScreen = true }
        .onDisappear { model.askingOverAnotherScreen = false }
    }
}

/// The bar at the foot of a screen that opens `AskSheet`. Shown when Ask has a brain to answer, or a
/// thread already under way. With no brain there is nothing to ask: adding by hand stays where it is
/// on each screen (rule 12).
private struct AsksFromHere: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var asking = false

    private var label: String {
        let waiting = model.pending.count
        if waiting > 0 {
            return "Ask Inglenook. \(waiting) waiting for you"
        }
        return model.exchanges.isEmpty ? "Ask Inglenook" : "Carry on in Ask"
    }

    func body(content: Content) -> some View {
        content
            // A bar, not an inset: the list fades out as it reaches it (docs/design/native.md).
            .safeAreaBar(edge: .bottom) {
                if model.brainAvailable || !model.exchanges.isEmpty {
                    Button {
                        asking = true
                    } label: {
                        Label {
                            // `Color.primary`: the tint on a bordered button's fill fails the
                            // accessibility audit's contrast check.
                            Text(label).foregroundStyle(Color.primary)
                        } icon: {
                            Image(systemName: "bubble.left")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    // On the button itself, before the bar's background: after it, the button's
                    // frame for VoiceOver took in the background, which runs under the tab bar,
                    // and its centre landed on a tab.
                    .accessibilityHint("Opens Ask over this screen")
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    // Opaque: over the bar's see-through material the label is sampled with
                    // whatever is behind it, and fails the audit's contrast check.
                    .background(.background)
                }
            }
            .sheet(isPresented: $asking) {
                AskSheet()
                    .environment(model)
            }
    }
}

extension View {
    /// Puts the Ask bar at the foot of this screen.
    func asksFromHere() -> some View {
        modifier(AsksFromHere())
    }
}
