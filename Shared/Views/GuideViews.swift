import InglenookCore
import SwiftUI

/// Today's line when the last change couldn't be saved. What is only in memory goes when Inglenook
/// locks, so the person is told while they can still do something about it.
struct SaveProblemSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let problem = model.saveProblem {
            Section {
                Label {
                    Text(problem)
                } icon: {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(Brand.ember)
                }
                Button("Try saving again") { model.retrySave() }
            }
        }
    }
}

/// The first-run list on Today: the promise in three lines, then what to switch on first. Each
/// step opens that source's own screen, which says what it reads, writes and sends before anything
/// is switched on. It stays until the person puts it away.
struct SetupSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !model.vault.app.setupHidden {
            Section("Welcome to Inglenook") {
                ForEach(SetupStep.promise, id: \.self) { Text($0) }
            }
            Section {
                ForEach(SetupStep.allCases) { step in
                    NavigationLink {
                        destination(step)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(step.title): \(step.status(in: model.vault))")
                            Text(step.line).font(.footnote)
                        }
                    }
                }
                Button("Put this list away") {
                    model.update { $0.app.setupHidden = true }
                }
            } header: {
                Text("Start here")
            } footer: {
                FooterText("Everything is off until you switch it on, and you can change each of these later in Settings.")
            }
        }
    }

    @ViewBuilder
    private func destination(_ step: SetupStep) -> some View {
        switch step {
        case .calendars: ConnectorView(manifest: ConnectorManifest.manifest(for: .calendar))
        case .reminders: ConnectorView(manifest: ConnectorManifest.manifest(for: .reminders))
        case .briefing: BriefingSettingsView()
        case .brain: BrainSettingsView()
        }
    }
}

/// Clean up, Find and Tidy at the top of Settings, for the sources that are switched on. They are
/// things to do, and used to sit three levels down, inside each source's switches.
struct ToolsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let policy = model.vault.policy
        let photos = policy.allows(.read, on: .photos)
        let diary = policy.allows(.read, on: .calendar) || policy.allows(.read, on: .reminders)
        if photos || diary {
            Section {
                if photos {
                    NavigationLink("Clean up photos") { PhotoCleanupView() }
                    NavigationLink("Find photos") { PhotoFindView() }
                }
                if diary {
                    NavigationLink("Tidy calendars and reminders") { TidyView() }
                }
            } header: {
                Text("Tools")
            } footer: {
                FooterText("For the sources you've switched on. Nothing moves or is deleted until you choose it.")
            }
        }
    }
}

/// A link under a question in Ask to the screen of Inglenook's own that does what it asks for.
/// Plain code picks it from the question's words, so it shows whichever brain answers.
struct AskShortcutRow: View {
    @Environment(AppModel.self) private var model
    let question: String

    var body: some View {
        if let shortcut = AskShortcut.match(question), shortcut.isAvailable(policy: model.vault.policy) {
            NavigationLink(shortcut.title) {
                switch shortcut {
                case .cleanUpPhotos: PhotoCleanupView()
                case .findPhotos: PhotoFindView()
                case .tidy: TidyView()
                }
            }
        }
    }
}
