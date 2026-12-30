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
            .lookRows()
        }
        if model.openedPreviousVault {
            Section {
                NoticeRow("Inglenook's last save was damaged, so it opened the one before. Anything changed since then isn't here.", kind: .warning)
                Button("OK") { model.openedPreviousVault = false }
            }
            .lookRows()
        }
        if !model.vault.unreadNames.isEmpty {
            Section {
                NoticeRow("This version couldn't read all of: \(model.vault.unreadNames.formatted(.list(type: .and))). Nothing is lost: it is kept sealed on this device, and a newer version will bring it back.", kind: .warning)
            }
            .lookRows()
        }
    }
}

/// Said once on Today, after Inglenook hid subscribed calendars that hold the same events as
/// another: which one it uses, which it hides here, and Undo. It changes only what Inglenook
/// shows, so it needed no tap first. Settings, Calendars lists them, each with Show again.
struct HiddenCalendarsNote: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let note = model.hiddenCalendarsNote {
            Section {
                NoticeRow(note)
                Button("Undo") { Task { await model.undoHiddenCalendars() } }
                    .accessibilityHint("Shows those calendars again in Inglenook")
                Button("OK") { model.hiddenCalendarsTold() }
            }
            .readingColumn(.first)
            .lookRows()
        }
    }
}

/// What was left of the set-up guide by someone it opened a first run for, calendars first. Each row
/// says what tapping it does, "Switch on", and opens that source's own screen, which says what it
/// reads, writes and sends before anything is switched on. It stays until the person puts it away.
struct SetupSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // An answered question isn't listed again, and with none left there is no list.
        let left = SetupStep.toCarryOn(in: model.vault)
        if !left.isEmpty {
            Section {
                ForEach(left) { step in
                    let done = step.isDone(in: model.vault)
                    NavigationLink {
                        destination(step)
                    } label: {
                        // No circle to tick: it read as a to-do list. The last line is the action,
                        // under the words at every text size, so the row keeps one layout.
                        VStack(alignment: .leading, spacing: 2) {
                            Text(done ? "\(step.title): \(step.status(in: model.vault))" : step.title)
                            Text(step.line).font(.footnote).foregroundStyle(Brand.inkMuted)
                            Text(step.actionLabel(in: model.vault))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.tint)
                                .padding(.top, 2)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                Button("Put this list away") {
                    model.update { $0.app.setupHidden = true }
                }
            } header: {
                Text("Start here")
            } footer: {
                FooterText(SetupStep.startHereFooter)
            }
            .lookRows()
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
                case .mailDates: MailDatesView()
                case .cleanUpMail: MailCleanUpView()
                case .pinAtHome: HomePinsView()
                }
            }
        }
    }
}

/// The set-up guide as the sheet it is, for a shot and for a test.
struct SetUpGuideShot: View {
    @State private var showing = false

    var body: some View {
        HelpSettingsView()
            .task {
                // A sheet opened as the tabs appear is sometimes dropped.
                try? await Task.sleep(for: .seconds(0.7))
                showing = true
            }
            .sheet(isPresented: $showing) { OnboardingView().talksInFront() }
    }
}
