import InglenookCore
import SwiftUI

// The setup one person's devices share, on Settings, Screens, Your devices (31 Dec 2026): which setup to keep, what
// is left to finish on this device, the AI keys, and the way back for 7 days.

/// "Which setup do you want to keep?", asked once on a device that was set up already.
struct SetupChoiceSection: View {
    @Environment(AppModel.self) private var model
    let choice: SetupChoice

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("This \(AppModel.familyDeviceKind)").font(.headline)
                Text("In use now")
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(choice.others.isEmpty ? "Your other devices" : choice.others.formatted(.list(type: .and)))
                    .font(.headline)
                Text(choice.othersLastUsed.map { "Last used \($0.formatted(date: .abbreviated, time: .omitted))" } ?? "Last use not known")
            }
            Button("Keep this \(AppModel.familyDeviceKind)'s setup") { model.chooseSetup(keepMine: true) }
                .accessibilityHint("Your other devices change to match")
            Button("Use the setup from your other devices") { model.chooseSetup(keepMine: false) }
                .accessibilityHint("This \(AppModel.familyDeviceKind) changes to match")
        } header: {
            SectionHeader("Which setup do you want to keep?")
        } footer: {
            FooterText("Only settings are chosen. People, meals, bills and collections from both are put together. The other setup is kept for \(SetupAside.days) days.")
        }
        .fixedSize(horizontal: false, vertical: true)
        .disabled(model.ownDevicesActivity.syncing)
        .lookRows()

        if !choice.changes.isEmpty {
            Section {
                ForEach(choice.changes, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
            } header: {
                SectionHeader("What would change here")
            } footer: {
                FooterText("This is what using the setup from your other devices would change.")
            }
            .lookRows()
        }
    }
}

/// Sources on for your devices that wait for you here, the AI keys, and going back.
struct SetupMemberSections: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let waiting = model.vault.setupToFinish
        if !waiting.isEmpty {
            Section {
                ForEach(waiting, id: \.self) { SetupFinishRow(id: $0) }
            } header: {
                SectionHeader("To finish on this \(AppModel.familyDeviceKind)")
            } footer: {
                FooterText("These are on for your other devices. Until you finish one here, Inglenook reads nothing from it on this \(AppModel.familyDeviceKind).")
            }
            .lookRows()
        }

        Section {
            Toggle("Share my AI keys between these devices", isOn: Binding(
                get: { model.vault.setupHere.shareKeys },
                set: { model.setSharesAIKeys($0) }
            ))
        } header: {
            SectionHeader("AI keys")
        } footer: {
            FooterText("Your Claude, ChatGPT and Gemini keys are shared between these devices, sealed so only they can open them. Nobody else gets them. Other sign-ins and tokens are never sent.")
        }
        .lookRows()
    }
}

private struct SetupFinishRow: View {
    @Environment(AppModel.self) private var model
    let id: ConnectorID

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(ConnectionRun.name(of: id))
            Text("Needs you on this \(AppModel.familyDeviceKind)").foregroundStyle(Brand.inkMuted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        // These have a screen of their own to sign in, give a token or agree on.
        if [.gmail, .homeAssistant, .webSearch].contains(id) {
            NavigationLink("Finish \(ConnectionRun.name(of: id))") { ConnectorView(manifest: ConnectorManifest.manifest(for: id)) }
        } else {
            Button("Switch on \(ConnectionRun.name(of: id))") { Task { await model.finishSetup(id) } }
        }
    }
}

/// The setup not chosen, while it is kept.
struct SetupAsideSection: View {
    @Environment(AppModel.self) private var model
    @State private var asking = false

    private func warning(_ aside: SetupAside) -> String {
        let device = AppModel.familyDeviceKind, inGroup = model.vault.ownDevices != nil
        guard aside.wasThisDevice else { return inGroup ? "This changes your other devices too." : "Only this \(device) changes." }
        var words = inGroup ? "This \(device) goes back to how it was and stops syncing. Your other devices stay as they are."
            : "Only this \(device) changes."
        if !model.vault.setupKeysGoingBackRemoves.isEmpty {
            words += " AI keys it only got from your other devices are removed from it."
        }
        return words
    }

    var body: some View {
        if let aside = model.vault.setupHere.aside, !aside.isExpired(at: Date()) {
            Section {
                Button(aside.goBackTitle(device: AppModel.familyDeviceKind)) { asking = true }
                    .confirmationDialog(aside.goBackTitle(device: AppModel.familyDeviceKind) + "?", isPresented: $asking,
                                        titleVisibility: .visible) {
                        Button("Go back") { Task { await model.goBackSetup() } }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text(warning(aside))
                    }
            } footer: {
                FooterText("Kept until \(aside.until.formatted(date: .abbreviated, time: .omitted)).")
            }
            .lookRows()
        }
    }
}

/// After a device was removed: it may still hold the keys.
struct SetupRemovedSection: View {
    var body: some View {
        Section {
            NoticeRow("It may still hold your AI keys. Make new ones on their websites if it's lost.", kind: .warning)
            ForEach(Self.pages, id: \.name) { page in
                if let url = URL(string: page.address) { Link("\(page.name) keys", destination: url) }
            }
        }
        .lookRows()
    }

    private static let pages = [
        (name: "Claude", address: "https://platform.claude.com/settings/keys"),
        (name: "ChatGPT", address: "https://platform.openai.com/api-keys"),
        (name: "Gemini", address: "https://aistudio.google.com/apikey")
    ]
}

/// What Inglenook knows: the setup set aside, to delete (rule 6).
struct SetupKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let aside = model.vault.setupHere.aside, !aside.isExpired(at: Date()) {
            Section {
                ValueRow(aside.wasThisDevice ? "How this device was" : "How your other devices were",
                         value: "Until \(aside.until.formatted(date: .abbreviated, time: .omitted))")
                DangerButton("Delete it") { model.forgetSetupAside() }
            } header: {
                SectionHeader("A setup set aside")
            } footer: {
                FooterText("The setup you didn't choose when your devices were put together. To go back to it, open Settings, Screens, Your devices.")
            }
            .lookRows()
        }
    }
}
