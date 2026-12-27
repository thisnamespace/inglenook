import InglenookCore
import SwiftUI

/// "Ask AI to build it", at the top of a screen that would otherwise be filled in by hand (Michael,
/// 26 Dec 2026). A few words, typed or dictated, become a question in Ask, and what comes back is a
/// card to confirm. Nothing is added until then. Not there on a device with no brain to ask.
struct AskToBuildSection: View {
    @Environment(AppModel.self) private var model
    let build: AskToBuild
    var feature: BrainFeature = .ask
    @State private var words = ""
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
                    Button("Build it", systemImage: "sparkles") {
                        guard let prompt = build.prompt(words) else { return }
                        words = ""
                        IntentInbox.shared.pendingAsk = HandedAsk(prompt, for: feature)
                    }
                    .disabled(build.prompt(words) == nil)
                    .accessibilityIdentifier("ask-to-build")
                } else {
                    let manifest = ConnectorManifest.manifest(for: build.connector)
                    NavigationLink("Let AI add to \(manifest.name)") { ConnectorView(manifest: manifest) }
                }
            } header: {
                SectionHeader("Ask AI to build it")
            } footer: {
                FooterText(allowed
                    ? (typeSize.isAccessibilitySize ? "\(build.placeholder). " : "") + "Say it in a sentence. \(model.brain(for: feature).kind.noun.capitalizedFirst) drafts it in Ask, and nothing is added until you confirm."
                    : "AI can't add here yet. Choose Read and write to let it draft things for you to confirm.")
            }
            .lookRows()
        }
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
