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

/// The same on Home, with Undo in its menu.
struct HomeHiddenCalendarsCard: View {
    @Environment(AppModel.self) private var model
    let card: HomeCard?

    var body: some View {
        if let note = model.hiddenCalendarsNote {
            HomeNoteCard(card, title: "The same calendar twice", lines: [HomeNoteLine(words: note)],
                     also: [HomeNoteChoice("Undo", "arrow.uturn.backward") { Task { await model.undoHiddenCalendars() } }]) {
                Button("OK") { model.hiddenCalendarsTold() }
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
                case .mailDates: MailDatesView()
                case .cleanUpMail: MailCleanUpView()
                case .pinAtHome: HomePinsView()
                }
            }
        }
    }
}
