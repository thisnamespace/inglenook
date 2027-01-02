import InglenookCore
import SwiftUI

/// "Ask AI to build it", at the top of a screen that would otherwise be filled in by hand (Michael,
/// 26 Dec 2026). A few words, typed or dictated, are drafted into cards to confirm, right here and
/// apart from the conversation in Ask (28 Dec 2026). Nothing is added until then. Not there on a
/// device with no brain to ask.
struct AskToBuildSection: View {
    @Environment(AppModel.self) private var model
    let build: AskToBuild
    var feature: BrainFeature = .ask
    @State private var words = ""
    @State private var ask = InlineAsk()
    /// Put away as Build it is tapped: nothing else on these screens puts the keyboard away, and it
    /// covered the answer and the tab bar (28 Dec 2026).
    @FocusState private var typing: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if model.brainAvailable(for: feature) {
            let allowed = model.vault.policy.allows(.write, on: build.connector)
            Section {
                if allowed {
                    // At the accessibility sizes the example doesn't fit in the field, so the field says
                    // "Describe it" and the example moves to the footer (design pass, group 6).
                    TextField(typeSize.isAccessibilitySize ? "Describe it" : build.placeholder, text: $words, axis: .vertical)
                        .lineLimit(1...6)
                        .accessibilityLabel("What to build")
                        .accessibilityIdentifier("ask-to-build-words")
                        .focused($typing)
                        .disabled(ask.isWorking)
                        .hosts(ask, model: model)
                        // Drafted: the field is ready for the next thing. After a failure the words stay.
                        .onChange(of: ask.isWorking) { _, working in
                            if !working, !ask.waiting(in: model).isEmpty { words = "" }
                        }
                    // Only once there is something to build from: turned off, it looked the same as on.
                    if !ask.isWorking, build.prompt(words) != nil {
                        Button("Build it", systemImage: "sparkles") {
                            guard let prompt = build.prompt(words) else { return }
                            typing = false
                            ask.start(prompt, for: feature, typed: true, model: model)
                        }
                        .accessibilityIdentifier("ask-to-build")
                    }
                    InlineAskRows(ask: ask)
                } else {
                    let manifest = ConnectorManifest.manifest(for: build.connector)
                    NavigationLink("Let AI add to \(manifest.name)") { ConnectorView(manifest: manifest) }
                }
            } header: {
                SectionHeader("Ask AI to build it")
            } footer: {
                FooterText(allowed
                    ? (typeSize.isAccessibilitySize ? "\(build.placeholder). " : "") + "\(model.brain(for: feature).kind.noun.capitalisedFirst) drafts it. Nothing is added until you confirm."
                    : "AI can't add here until you choose Read and write.")
            }
            .lookRows()
        }
    }
}
