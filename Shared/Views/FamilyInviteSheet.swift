import InglenookCore
import SwiftUI
import UniformTypeIdentifiers

extension View {
    /// Opens Family over whatever is showing when an invite was tapped, once Inglenook is unlocked.
    func familyInviteSheet() -> some View { modifier(FamilyInviteSheet()) }
}

private struct FamilyInviteSheet: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        let activity = model.familyActivity
        content.sheet(isPresented: Binding(get: { activity.inviteOpened && model.state == .unlocked },
                                           set: { if !$0 { activity.inviteOpened = false } })) {
            NavigationStack {
                FamilyView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { activity.inviteOpened = false }
                        }
                    }
            }
            .environment(model)
        }
    }
}

/// "Got an invite?": pastes a link that was copied rather than tapped.
struct FamilyPasteInviteSection: View {
    @Environment(AppModel.self) private var model
    @Binding var problem: String?
    @State private var looking = false

    var body: some View {
        Section {
            if looking {
                ProgressView("Looking up the invite")
            } else {
                PasteButton(supportedContentTypes: [.url, .plainText]) { providers in
                    guard let provider = providers.first else { return }
                    if provider.canLoadObject(ofClass: URL.self) {
                        _ = provider.loadObject(ofClass: URL.self) { url, _ in
                            let link = url?.absoluteString ?? ""
                            Task { @MainActor in await look(link) }
                        }
                    } else {
                        _ = provider.loadObject(ofClass: String.self) { text, _ in
                            let link = text ?? ""
                            Task { @MainActor in await look(link) }
                        }
                    }
                }
                .buttonBorderShape(.capsule)
                .accessibilityIdentifier("family-paste-invite")
            }
        } header: {
            SectionHeader("Got an invite?")
        } footer: {
            FooterText("Tap the link in Messages or Mail and Inglenook opens here. If you copied it instead, paste it. The code to compare comes after you join.")
        }
        .lookRows()
    }

    private func look(_ pasted: String) async {
        guard !looking else { return }
        looking = true
        problem = await model.lookUpFamilyInvite(pasted)
        looking = false
    }
}
