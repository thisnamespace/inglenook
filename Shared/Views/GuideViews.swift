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

/// The first-run list on Today: what the walk-through didn't get to. Each step
/// opens that source's own screen, which says what it reads, writes and sends before anything is
/// switched on. It stays until the person puts it away. The promise itself is in `OnboardingView`.
struct SetupSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // Only what the walk-through was closed before: an answered question isn't listed again,
        // and with none left there is no list.
        let left = SetupStep.left(in: model.vault)
        if !model.vault.app.setupHidden, !left.isEmpty {
            Section {
                ForEach(left) { step in
                    let done = step.isDone(in: model.vault)
                    NavigationLink {
                        destination(step)
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(done ? AnyShapeStyle(.tint) : AnyShapeStyle(Brand.inkMuted))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(step.title): \(step.status(in: model.vault))")
                                Text(step.line).font(.footnote).foregroundStyle(Brand.inkMuted)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityValue(done ? "Done" : "To do")
                    }
                }
                Button("Put this list away") {
                    model.update { $0.app.setupHidden = true }
                }
            } header: {
                Text("Start here")
            } footer: {
                FooterText("Everything is off until you switch it on. You can change each of these later in Settings.")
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
