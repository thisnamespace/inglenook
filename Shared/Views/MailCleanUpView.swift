import InglenookCore
import SwiftUI

/// Clean up for email: the newsletters still in the inbox, by sender, with how many. The user ticks which go,
/// and says yes to the batch. They are labelled and archived, never deleted, with Undo. Read and write is asked
/// for only here, the first time something is to be archived.
struct MailCleanUpView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var confirming = false
    @State private var leaving: NewsletterGroup?

    private var mail: MailDesk { model.mail }
    private var hasBar: Bool { model.mailState == .on && (mail.groups?.isEmpty == false || mail.archived != nil) }

    var body: some View {
        Form {
            if model.mailState != .on {
                MailNotReadySections()
            } else if let groups = mail.groups {
                found(groups)
                // At the largest text it took half the screen from the list, so there it is the end of the page.
                if hasBar, typeSize.isAccessibilitySize {
                    Section { bar }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .lookRows()
                }
            } else {
                Section { scanning }
                .lookRows()
            }
        }
        .pushedTitle("Clean up email")
        .lookPage()
        .safeAreaInset(edge: .bottom) {
            if hasBar, !(typeSize.isAccessibilitySize && mail.groups != nil) { bar }
        }
        .task(id: model.mailState) {
            if mail.groups == nil { await model.scanForNewsletters() }
        }
        .sheet(item: $leaving) { UnsubscribeSheet(group: $0).talksInFront() }
        .confirmationDialog("Archive \(MailCleanUp.emails(mail.chosenIDs.count))?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Archive them") { Task { await model.archiveChosenNewsletters() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("They leave the inbox and get the label \(MailCleanUp.noiseLabel) in Gmail. Nothing is deleted, and you can undo it here.")
        }
    }

    @ViewBuilder private var scanning: some View {
        if let problem = mail.scanProblem {
            NoticeRow(problem.message, kind: .problem)
            Button("Try again") { Task { await model.scanForNewsletters() } }
        } else if mail.scanned.total > 0 {
            ProgressView(value: Double(mail.scanned.done), total: Double(mail.scanned.total)) {
                Text("Looking for newsletters")
            } currentValueLabel: {
                Text("\(mail.scanned.done) of \(mail.scanned.total)")
            }
        } else {
            ProgressView("Looking for newsletters")
        }
    }

    @ViewBuilder private func found(_ groups: [NewsletterGroup]) -> some View {
        if groups.isEmpty {
            EmptyState(title: "No newsletters", systemImage: "checkmark.circle",
                       message: "Nothing in the last \(MailCleanUp.days) days of your inbox comes from a mailing list.")
        } else {
            let senders = model.vault.mail.knownSenders
            Section {
                ForEach(groups) { group in
                    row(group, known: MailCleanUp.isFromKnownSender(group, senders: senders))
                }
            } header: {
                SelectionHeader(title: MailCleanUp.summary(groups),
                                ids: groups.filter { !MailCleanUp.isFromKnownSender($0, senders: senders) }.map(\.id),
                                chosen: Bindable(mail).chosen)
            } footer: {
                FooterText("From the newest \(MailCleanUp.most) emails of the last \(MailCleanUp.days) days, leaving out starred ones. Inglenook read only who sent each one, never what it says.")
            }
            .lookRows()
        }
        Section {
            Button("Look again") {
                mail.groups = nil
                Task { await model.scanForNewsletters() }
            }
            .disabled(mail.scanning || mail.archiving)
        }
        .lookRows()
    }

    /// One sender: a tick that chooses all of it, and a way out of the list if there is one.
    @ViewBuilder private func row(_ group: NewsletterGroup, known: Bool) -> some View {
        let ticked = mail.chosen.contains(group.id)
        VStack(alignment: .leading, spacing: 4) {
            Button {
                if ticked { mail.chosen.remove(group.id) } else { mail.chosen.insert(group.id) }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: ticked ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(ticked ? Color.accentColor : Brand.inkMuted)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.name).foregroundStyle(Color.primary)
                        Text(group.fromAddress).font(.footnote).foregroundStyle(Brand.inkMuted)
                        Text(MailCleanUp.emails(group.count) + (known ? ", on your list of senders" : ""))
                            .font(.footnote)
                            .foregroundStyle(Brand.inkMuted)
                    }
                    Spacer(minLength: 0)
                }
                .multilineTextAlignment(.leading)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityAddTraits(ticked ? .isSelected : [])
            .accessibilityIdentifier("newsletter-\(group.id)")
            if mail.unsubscribed.contains(group.id) {
                Text("Asked them to unsubscribe you").font(.footnote).foregroundStyle(Brand.inkMuted)
            } else if group.unsubscribe != nil || group.unsubscribePage != nil {
                Button { leaving = group } label: { Text("Unsubscribe").tapHeight() }
                    .accessibilityLabel("Unsubscribe from \(group.name)")
            }
        }
        // Two buttons in one row: each takes only its own taps.
        .buttonStyle(.borderless)
    }

    /// What the last batch did, with Undo, then Archive, or the way to allow it.
    private var bar: some View {
        SelectionActionBar(result: mail.result ?? mail.note?.text) {
            if mail.archived != nil {
                Button { Task { await model.undoArchive() } } label: { Text("Undo").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                    .disabled(mail.archiving)
                    .accessibilityHint("Puts them back in the inbox")
            }
            if mail.groups?.isEmpty == false {
                if model.vault.mailAccess >= .readWrite {
                    Button { confirming = true } label: {
                        Text(mail.archiving ? "Working" : "Archive \(MailCleanUp.emails(mail.chosenIDs.count))").frame(maxWidth: .infinity)
                    }
                    .disabled(mail.chosen.isEmpty || mail.archiving || model.mailArchiveRefusal != nil)
                    .accessibilityIdentifier("mail-archive")
                    if let refusal = model.mailArchiveRefusal { Text(refusal + ".").font(.footnote) }
                } else {
                    // Asked for only now that there is something to archive.
                    Button { allowArchiving() } label: { Text("Allow archiving").frame(maxWidth: .infinity) }
                        .disabled(mail.signingIn)
                        .accessibilityHint("Sets Gmail to Read and write, and opens Google's page to agree to it")
                        .accessibilityIdentifier("mail-allow-archiving")
                    Text("Gmail is at Read only. Archiving needs Read and write, and Google asks you to agree.")
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                }
            }
        }
    }

    private func allowArchiving() {
        var grant = model.vault.policy.grant(for: .gmail)
        grant.access = .readWrite
        Task { await model.setGrant(grant, for: .gmail) }
    }
}

/// Before anything goes to a sender: the address it goes to, and what it tells them. One tap sends one request
/// (rule 4). A sender with no one-click has its own page, which the user's tap opens in their browser.
struct UnsubscribeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let group: NewsletterGroup
    @State private var sending = false
    @State private var outcome: (message: String, worked: Bool)?

    var body: some View {
        NavigationStack {
            Form {
                if let way = group.unsubscribe {
                    Section {
                        HostRow(host: way.host)
                        if let outcome {
                            NoticeRow(outcome.message, kind: outcome.worked ? .done : .problem)
                        } else {
                            Button(sending ? "Asking" : "Unsubscribe") { send() }
                                .disabled(sending)
                                .accessibilityIdentifier("unsubscribe-send")
                        }
                    } header: {
                        SectionHeader("One request goes to")
                    } footer: {
                        FooterText("The address is the one \(group.name) put in its email. It tells them your address is in use, and nothing else: no sign-in and no cookies. Inglenook asks once, and lists it in the Sent log.")
                    }
                    .lookRows()
                }
                if let page = group.unsubscribePage, let host = page.host, group.unsubscribe == nil || outcome?.worked == false {
                    Section {
                        HostRow(host: host)
                        Button("Open their page") { openURL(page) }
                    } header: {
                        SectionHeader("Their own page")
                    } footer: {
                        FooterText("Opens in your browser, where they may ask you to confirm. The address may say which subscriber you are.")
                    }
                    .lookRows()
                }
            }
            .lookPage()
            .navigationTitle(group.name)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(.close)
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 360)
        #endif
    }

    private func send() {
        sending = true
        Task {
            outcome = await model.unsubscribe(from: group)
            sending = false
        }
    }
}
