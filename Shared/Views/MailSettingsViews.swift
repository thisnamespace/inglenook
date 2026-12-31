import InglenookCore
import SwiftUI

/// What Settings, Connections, Gmail adds under the usual rows: who is signed in, with Sign out, the two
/// screens, the senders to look out for, and the approval for archiving (rule 6: all of it to see and delete).
/// That a build isn't set up for it is said beside the choice it turns off (`MailNotSetUpRow`).
struct MailSourceSections: View {
    @Environment(AppModel.self) private var model
    @State private var typed = ""
    @State private var senderProblem: String?

    private var mail: MailDesk { model.mail }

    var body: some View {
        let state = model.mailState
        if state == .notSetUp || state == .off { SimplerThanGmailSection() }
        if state != .notSetUp {
            account(state)
            if state == .on {
                Section {
                    NavigationLink { MailDatesView() } label: { ValueRow("Dates in your email", value: mail.finds.isEmpty ? "None" : String(mail.finds.count)) }
                    NavigationLink("Clean up email") { MailCleanUpView() }
                } footer: {
                    FooterText("Inglenook looks for dates when you open it.")
                }
                .lookRows()
            }
            if state != .off { senders }
            if model.vault.policy.allows(.write, on: .gmail) { approval }
        }
    }

    // MARK: Signing in and out

    @ViewBuilder private func account(_ state: MailState) -> some View {
        Section {
            if mail.signingIn {
                ProgressView("Waiting for Google")
            } else if state == .signInAgain {
                NoticeRow("Google's sign-in is over, so Inglenook can't see your email.", kind: .warning)
                MailSignInButton()
            } else if let note = mail.note {
                NoticeRow(note.text, kind: note.worked ? .done : .problem)
            }
            if state != .off {
                if !model.vault.mail.address.isEmpty { ValueRow("Account", value: model.vault.mail.address) }
                DangerButton("Sign out") { Task { await model.setGrant(.off, for: .gmail) } }
                    .disabled(mail.signingIn)
                    .accessibilityHint("Tells Google to forget Inglenook, and deletes the sign-in here")
            }
            HowThisWorksLink("How Gmail works here", paragraphs: Self.facts)
        } footer: {
            FooterText("Choosing Read only opens Google's own sign-in page. Inglenook never sees your password. Off signs out.")
        }
        .lookRows()
    }

    private static let facts = [
        "Read only finds dates and answers questions such as whether the school has emailed. Read and write adds one thing: archiving the newsletters you choose. Google asks you to agree each time you go further.",
        "Google's words for Read and write cover more than Inglenook does. It never deletes an email and never sends one.",
        "Emails are read on this device, held in memory while Inglenook looks at them, and dropped. The sign-in is kept in the vault, with the id of each email you added from or skipped, so it isn't offered again.",
        "No AI off this device is ever shown an email, whatever you choose elsewhere. With Apple's on-device AI chosen for Mail, it reads one email at a time here.",
        "One-time codes, password resets and bank security messages are left alone.",
        "Signing out tells Google to forget Inglenook and deletes the sign-in. An encrypted copy never holds it. If you erase Inglenook without signing out first, remove it under Security in your Google account."
    ]

    // MARK: Senders

    private var senders: some View {
        Section {
            ForEach(model.vault.mail.senders) { sender in MailSenderRow(sender: sender) }
            AddRow("Name, then email address", text: $typed, addLabel: "Add sender", wraps: true) {
                guard !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                senderProblem = model.addMailSender(typed)
                if senderProblem == nil { typed = "" }
            }
            .plainInput()
            if let senderProblem { NoticeRow(senderProblem, kind: .problem) }
        } header: {
            SectionHeader("Senders to look out for")
        } footer: {
            FooterText("Such as Riverside School, office@riverside-school.example.com. Every email from them is looked at for a date, and one that only pretends to be from them gets a warning.")
        }
        .lookRows()
    }

    // MARK: Approval

    private var approval: some View {
        let grant = model.vault.policy.grant(for: .gmail)
        return Section {
            Picker(MailCleanUp.archiveSummary, selection: Binding(
                get: { grant.approval(for: MailCleanUp.archiveTool) },
                set: { choice in
                    var next = grant
                    next.approvals[MailCleanUp.archiveTool] = choice == .ask ? nil : choice
                    Task { await model.setGrant(next, for: .gmail) }
                })) {
                ForEach([Approval.ask, .never], id: \.self) { Text($0.label).tag($0) }
            }
            .tint(Brand.inkMuted)
        } header: {
            SectionHeader("Changes to your email")
        } footer: {
            FooterText("Archiving always asks you first, and no AI can do it or suggest it. An unsubscribe always asks too.")
        }
        .lookRows()
    }
}

/// One sender on the list, with where it came from, and Delete.
private struct MailSenderRow: View {
    @Environment(AppModel.self) private var model
    let sender: MailSender

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Read together, so an address is never heard with nobody's name to it.
            VStack(alignment: .leading, spacing: 4) {
                Text(sender.name)
                HostRow(host: sender.domain).font(.footnote).foregroundStyle(Brand.inkMuted)
                Text("\(sender.provenance), \(sender.addedAt.formatted(date: .abbreviated, time: .omitted))")
                    .font(.footnote)
                    .foregroundStyle(Brand.inkMuted)
            }
            .accessibilityElement(children: .combine)
            DangerButton("Delete", sharesRow: true) { model.removeMailSender(sender.id) }
                .buttonStyle(.borderless)
                .accessibilityLabel("Delete \(sender.name)")
        }
        .padding(.vertical, 2)
    }
}

/// What Inglenook knows, Email: the sign-in, the senders and the ids kept, once there are any (rule 6).
struct MailKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let account = model.vault.mail, handled = model.vault.handledMailIDs.count
        if account != MailAccount.none || handled > 0 {
            Section {
                if account.isSignedIn { ValueRow("Signed in to Gmail", value: account.address.isEmpty ? "Yes" : account.address) }
                if account != MailAccount.none {
                    SourceSettingsLink(id: .gmail) { Text(account.senders.isEmpty ? "Open Gmail" : "Senders to look out for: \(account.senders.count)") }
                }
                if handled > 0 {
                    ValueRow("Emails added from or skipped", value: String(handled))
                    DangerButton("Clear") { model.update { $0.forgetHandledMail() } }
                        .accessibilityLabel("Clear emails added from or skipped")
                }
            } header: {
                SectionHeader("Email")
            } footer: {
                FooterText("The sign-in, the senders you listed, and a number for each email you dealt with. Never what an email says or who sent it.")
            }
            .lookRows()
        }
    }
}

/// Under "Inglenook may", in a build with no Google client id: why the choice can't be made.
struct MailNotSetUpRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.mailState == .notSetUp {
            NoticeRow("Not set up in this build. Gmail needs a sign-in client from Google, so it can't be switched on here.")
        }
    }
}
