import InglenookCore
import SwiftUI

/// Dates in your email: each date found in a recent message, with who sent it, what Gmail made of them and any
/// warning above everything else. Add opens the event or reminder form filled in, and nothing is added until it
/// is saved there (rule 4). What was found is in memory only, and gone at a lock (rule 6).
struct MailDatesView: View {
    @Environment(AppModel.self) private var model
    @State private var form: MailForm?
    @State private var added: String?

    private var mail: MailDesk { model.mail }

    var body: some View {
        Form {
            if model.mailState == .on {
                if let sender = mail.offered { offer(sender) }
                ForEach(mail.finds) { find in
                    Section {
                        MailFindRow(find: find) { seed in
                            form = MailForm(find: find, seed: seed)
                        } onReminder: { form = MailForm(find: find, seed: nil) } onSkip: { model.skipMailFind(find) }
                    }
                    .lookRows()
                }
                state
            } else {
                MailNotReadySections()
            }
        }
        .pushedTitle("Dates in your email")
        .lookPage()
        .resultBanner($added)
        .task { model.lookForMailDatesIfDue() }
        .sheet(item: $form) { open in
            Group {
                if let seed = open.seed {
                    EventEditorView(seed: seed, onSaved: { _ in saved(open.find) })
                } else {
                    ReminderEditorView(seed: ReminderSeed(title: open.find.suggestion.draft.cleanTitle, due: open.find.suggestion.draft.start,
                                                          dueHasTime: !open.find.suggestion.draft.isAllDay),
                                       onSaved: { saved(open.find) })
                }
            }
            .environment(\.keepsNoPlace, true)
            .talksInFront()
        }
    }

    /// Looking, what went wrong, or that there is nothing, and Look again.
    @ViewBuilder private var state: some View {
        Section {
            if mail.looking {
                ProgressView("Looking in your email")
            } else {
                if let problem = mail.lookProblem {
                    NoticeRow(problem.message, kind: .problem)
                } else if mail.finds.isEmpty {
                    EmptyState(title: "No dates waiting", systemImage: "envelope.open",
                               message: "Inglenook looks at recent email from the senders you list, and for words such as match, trip or appointment.")
                }
                Button("Look again") { Task { await model.lookForMailDates() } }
            }
            SourceSettingsLink(id: .gmail) { Text("Senders to look out for") }
        } footer: {
            FooterText("Add opens the form filled in, and nothing is added until you save it. Inglenook reads email on this device and keeps none of it.")
        }
        .lookRows()
    }

    /// After a date from a sender Gmail checked was added: whether to look at everything they send.
    private func offer(_ sender: MailSender) -> some View {
        Section {
            Text("Look for dates in everything from \(sender.name)?").fixedSize(horizontal: false, vertical: true)
            HostRow(host: sender.domain)
            Button("Yes, look at their email") { model.acceptOfferedMailSender() }
            Button("Not now") { mail.offered = nil }
        } footer: {
            FooterText("Adds them to your list of senders, which is in Settings, Connections, Gmail. To stop Inglenook asking, set Email to Off in What Inglenook knows.")
        }
        .lookRows()
    }

    private func saved(_ find: MailFind) {
        added = "Added \(find.suggestion.draft.cleanTitle)."
        model.mailFindAdded(find)
    }
}

/// The form Add opened, for one date.
private struct MailForm: Identifiable {
    let id = UUID()
    let find: MailFind
    /// The event form, on a new event or on one already in the calendar. Nil for the reminder form.
    let seed: EditorSeed?
}

/// One date from an email: the warning first, then what and when, then who it is really from.
struct MailFindRow: View {
    let find: MailFind
    let onOpen: (EditorSeed) -> Void
    let onReminder: () -> Void
    let onSkip: () -> Void

    private var suggestion: MailSuggestion { find.suggestion }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(suggestion.provenance.warnings, id: \.self) { NoticeRow($0.text, kind: .warning) }
            VStack(alignment: .leading, spacing: 2) {
                Label(suggestion.draft.cleanTitle, systemImage: suggestion.kind == .event ? "calendar" : "checklist")
                    .font(.headline)
                Text(when)
                // The address, never the name on its own: a name can say anything.
                Text("From \(suggestion.provenance.fromAddress)").font(.footnote).foregroundStyle(Brand.inkMuted)
                Text(suggestion.provenance.senderCheck.label).font(.footnote).foregroundStyle(Brand.inkMuted)
                if !suggestion.provenance.snippet.isEmpty {
                    Text(suggestion.provenance.snippet).font(.footnote).foregroundStyle(Brand.inkMuted).lineLimit(3)
                }
                if let readBy = suggestion.readBy {
                    Text("Found by \(BrainKind.inSentence(readBy))").font(.footnote).foregroundStyle(Brand.inkMuted)
                }
            }
            .accessibilityElement(children: .combine)
            FoundDayActions(found: FoundDay(suggestion, calendar: .current), draft: suggestion.draft,
                            onAddReminder: suggestion.kind == .reminder ? onReminder : nil, onOpen: onOpen, onSkip: onSkip)
        }
        .padding(.vertical, 6)
    }

    private var when: String {
        let draft = suggestion.draft
        let day = draft.start.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
        let prefix = suggestion.kind == .reminder ? "Due " : ""
        if draft.isAllDay { return prefix + day }
        let start = draft.start.formatted(.dateTime.hour().minute())
        guard suggestion.kind == .event else { return prefix + day + ", " + start }
        return day + ", " + start + " to " + draft.end.formatted(.dateTime.hour().minute())
    }
}

/// On Home, straight under the date, while there are dates from email waiting: how many, and the first few.
/// It opens them; Add and Skip are there, beside who sent each one.
struct MailFoundSection: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door

    var body: some View {
        // The ones an automation or Siri handed over, whether or not Gmail is on.
        SavedDetailsSection()
        SavedEmailsSection()
        let finds = model.mail.finds
        if !finds.isEmpty {
            Section {
                Button { door.sheet = .tool(.mailDates) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(MailLook.title(finds.count)).foregroundStyle(Color.primary)
                        Text(finds.prefix(3).map(\.suggestion.draft.cleanTitle).joined(separator: ", "))
                            .font(.footnote)
                            .foregroundStyle(Brand.inkMuted)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home-mail-dates")
                .accessibilityHint("Opens them, to add or skip each one")
            }
            .lookRows()
        }
    }
}

/// Why there is no email here, with the simpler way first: off, not in this build, or signed out by Google. Shown on both mail screens.
struct MailNotReadySections: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.mailState == .notSetUp || model.mailState == .off { SimplerThanGmailSection() }
        Section {
            switch model.mailState {
            case .notSetUp:
                EmptyState(title: "Not set up in this build", systemImage: "envelope",
                           message: "Gmail needs a sign-in client from Google, and this build of Inglenook has none.")
            case .off:
                EmptyState(title: "Gmail is off", systemImage: "envelope", message: "Turn it on in Settings, Connections, Gmail. Google asks you to sign in.")
                SourceSettingsLink(id: .gmail) { Text("Open Gmail in Settings") }
            case .signInAgain:
                EmptyState(title: "Signed out of Google", systemImage: "envelope.badge", message: "Google's sign-in is over, so Inglenook can't see your email.")
                MailSignInButton()
            case .on:
                EmptyView()
            }
        }
        .lookRows()
    }
}

/// Signs in again at the level already chosen.
struct MailSignInButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let note = model.mail.note { NoticeRow(note.text, kind: note.worked ? .done : .problem) }
        Button(model.mail.signingIn ? "Signing in" : "Sign in with Google") {
            Task { await model.setGrant(model.vault.policy.grant(for: .gmail), for: .gmail) }
        }
        .disabled(model.mail.signingIn)
        .accessibilityIdentifier("gmail-sign-in")
    }
}
