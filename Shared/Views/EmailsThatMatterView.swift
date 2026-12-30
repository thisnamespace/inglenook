import InglenookCore
import SwiftUI
#if os(iOS)
import Contacts
import ContactsUI
#endif

// "Emails that matter" (30 Dec 2026): how to have the emails that matter come to Inglenook by themselves, from
// any account in Apple's Mail app, with an automation the person makes in Shortcuts. Inglenook reads no mailbox, signs in
// to nothing and sends nothing. The rules are `EmailWatch` and `SavedEmail` in InglenookCore.

/// The guide: who, what to tap in Shortcuts, a test, and whether it works.
struct EmailsThatMatterView: View {
    @Environment(AppModel.self) private var model
    @State private var typed = ""
    @State private var yours = ""
    @State private var problem: String?
    @State private var testProblem: String?
    @State private var copied: WatchedSender.ID?
    @State private var net = EmailWatch.Net.everyone
    @State private var netIsSet = false
    @State private var hands = EmailWatch.Hands.details
    @State private var copiedWords = false
    @State private var copiedDescription = false
    #if os(iOS)
    @State private var picking = false
    #endif

    private static let facts = [
        "Apple's Mail app gets your email as it always has. When one comes that you asked for, the Shortcuts app hands it to Inglenook on this device. Nobody signs in to anything, and nothing is sent.",
        "It works with every account in Mail: iCloud, Gmail, Hotmail, Outlook and your own domain.",
        "With Only the details, Apple's AI reads the email inside Shortcuts, on this device while you choose On-Device there. Inglenook gets what it picked out, the subject and the sender. When it says there was nothing, none of that is kept.",
        "What it picks out is one line for each thing, such as an event, a bill or a refund. Plain code reads each line on this device, and a day or an amount it can't read is left empty for you. What comes waits sealed, so only Inglenook can open it, for up to 3 days. At most 20 wait at once, or fewer if you keep less in Settings, Connections, Capture, and the oldest gives way when something you saved yourself or a payment needs the room. Home says how many are waiting. A tap opens them and deletes the sealed copies. The email itself stays in Mail.",
        "Nothing goes in a calendar, a list or Bills until you add it. If a bill or an event is there already, Inglenook says so and offers to change it. Payments made are offered only with Save payments as you spend on, and while money is unlocked.",
        "Links in an email are never opened. A one-time code or a sign-in message is never kept. Bank account numbers, sort codes and card numbers are left out of every email, and links are left out of one about money, though a web name on its own stays.",
        "No AI off this device is shown them. With Apple's on-device brain chosen for Capture, it looks for dates in them here.",
        "Inglenook can't check who really sent an email. If one asks for money, look at it in Mail first, and pay on the company's own website or app. No amount shows outside Inglenook, or on these cards while money is locked.",
        "To stop, turn the automation off in Shortcuts. Switching Capture off deletes anything waiting."
    ]

    var body: some View {
        let watch = model.vault.emailWatch
        List {
            Section { status(watch) } footer: {
                FooterText("Any email with something in it comes here by itself: appointments, bookings, tickets, travel, school and clubs, bills, renewals, trials ending and refunds. Any account in Apple's Mail app works, with no sign-in and nothing sent.")
            }
            .lookRows()
            if model.captureOn {
                who
                if net == .chosen { senders(watch) }
                quickly
                steps
                test(watch)
                AskSiriSection()
            }
            Section { HowThisWorksLink("What is kept, and where", paragraphs: Self.facts) }
                .lookRows()
        }
        .pushedTitle("Emails that matter")
        .lookPage()
        .onAppear {
            model.savedEmails.guideIsOpen = true
            // Someone who has listed who matters opens on that.
            if !netIsSet, watch.senders.contains(where: { !$0.isYou }) { net = .chosen }
            netIsSet = true
        }
        // Going while locked is the lock itself, and it opens here again after it.
        .onDisappear { if model.state == .unlocked { model.savedEmails.guideIsOpen = false } }
        // One may come while this is on screen.
        .task {
            while !Task.isCancelled {
                model.countSavedEmails()
                try? await Task.sleep(for: .seconds(5))
            }
        }
        #if os(iOS)
        .background(ContactEmailPicker(isPresented: $picking) { name, address in add(name.isEmpty ? address : "\(name), \(address)") })
        #endif
    }

    // MARK: Whether it works

    @ViewBuilder private func status(_ watch: EmailWatch) -> some View {
        let now = watch.status(captureOn: model.captureOn, now: Date(), calendar: .current)
        switch now {
        case .captureOff:
            Text("Capture must be on. It keeps each email sealed until you open it.")
            Button("Turn on Capture") { Task { await model.turnOnCapture() } }
                .accessibilityIdentifier("emails-capture")
        case .working:
            NoticeRow(now.words, kind: .done).accessibilityIdentifier("emails-status")
        case .nothingYet, .quiet:
            NoticeRow(now.words, kind: .note).accessibilityIdentifier("emails-status")
        }
    }

    // MARK: Who

    private var who: some View {
        Section {
            Picker("Which emails", selection: $net) {
                ForEach(EmailWatch.Net.allCases) { Text($0.title).tag($0) }
            }
            .tint(Brand.inkMuted)
            .accessibilityIdentifier("emails-net")
            Text(net.line).font(.footnote).foregroundStyle(Brand.inkMuted).fixedSize(horizontal: false, vertical: true)
        } header: {
            SectionHeader("1. Which emails")
        }
        .lookRows()
        .onChange(of: net) {
            copiedWords = false
            copiedDescription = false
        }
    }

    private func senders(_ watch: EmailWatch) -> some View {
        Section {
            ForEach(watch.senders) { sender in
                VStack(alignment: .leading, spacing: 4) {
                    Text(sender.name)
                    HostRow(host: sender.address).font(.footnote).foregroundStyle(Brand.inkMuted)
                    // Words only: a list button with a symbol fails the audit at large sizes.
                    Button(copied == sender.id ? "Copied" : "Copy address") {
                        Clipboard.copy(sender.address, for: 600)
                        copied = sender.id
                    }
                    .buttonStyle(.borderless)
                    .frame(minHeight: 44)
                    .accessibilityLabel(copied == sender.id ? "Copied \(sender.name)" : "Copy \(sender.name)'s address")
                }
                .padding(.vertical, 2)
            }
            .onDelete { offsets in offsets.map { watch.senders[$0].id }.forEach { model.removeWatchedSender($0) } }
            AddRow("Name, then email address", text: $typed, addLabel: "Add sender", wraps: true) {
                if add(typed) { typed = "" }
            }
            .plainInput()
            #if os(iOS)
            Button("Choose from Contacts") { picking = true }
            #endif
            if let problem { NoticeRow(problem, kind: .problem) }
        } header: {
            SectionHeader("Who matters")
        } footer: {
            FooterText("The bank, the surgery, the school. Use the exact address they write from.")
        }
        .lookRows()
    }

    @discardableResult private func add(_ text: String) -> Bool {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        problem = model.addWatchedSender(text)
        return problem == nil
    }

    // MARK: The quick way

    private var quickly: some View {
        Section {
            if net == .everyone, let ready = EmailWatch.readyMade {
                Button("Add the shortcut") { open(ready) { problem = $0 } }
                    .accessibilityHint("Opens Shortcuts, where you look it over and tap Add Shortcut")
                    .accessibilityIdentifier("emails-add-shortcut")
            } else {
                Text("Copy the description, open Shortcuts and paste it where it says Describe a Shortcut. Apple Intelligence builds it for you to look over.")
                    .fixedSize(horizontal: false, vertical: true)
                Button(copiedDescription ? "Copied" : "Copy the description") {
                    Clipboard.copy(EmailWatch.description(net), for: 600)
                    copiedDescription = true
                }
                .accessibilityIdentifier("emails-copy-description")
                Button("Open Shortcuts") { open(EmailWatch.newShortcut) { problem = $0 } }
                    .accessibilityIdentifier("emails-describe")
            }
            ForEach(EmailWatch.builtChecks, id: \.self) { Text($0).font(.footnote).fixedSize(horizontal: false, vertical: true) }
        } header: {
            SectionHeader("2. The quick way")
        } footer: {
            FooterText("Check these three things in Shortcuts, in this order, before you leave it to run.")
        }
        .lookRows()
    }

    // MARK: What to tap

    private var steps: some View {
        Section {
            if net == .chosen {
                Picker("What Inglenook gets", selection: $hands) {
                    ForEach(EmailWatch.Hands.allCases) { Text($0.title).tag($0) }
                }
                .tint(Brand.inkMuted)
                .accessibilityIdentifier("emails-hands")
                Text(hands.line).font(.footnote).foregroundStyle(Brand.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(EmailWatch.steps(hands, from: net).enumerated()), id: \.offset) { step in
                Text("\(step.offset + 1). \(step.element)").fixedSize(horizontal: false, vertical: true)
            }
            if net == .everyone || hands == .details {
                Button(copiedWords ? "Copied" : "Copy the words for Use Model") {
                    Clipboard.copy(EmailWatch.words(net), for: 600)
                    copiedWords = true
                }
                .accessibilityIdentifier("emails-copy-words")
            }
            Button("Open Shortcuts") { open(EmailWatch.newShortcut) { problem = $0 } }
                .accessibilityIdentifier("emails-open-shortcuts")
        } header: {
            SectionHeader("Or step by step")
        } footer: {
            FooterText("Come back as often as you like: this page opens again when you unlock Inglenook.")
        }
        .lookRows()
    }

    // MARK: The test

    @ViewBuilder private func test(_ watch: EmailWatch) -> some View {
        Section {
            if let you = watch.you {
                Text(net == .everyone ? "Send yourself a test, to the account you chose. It should come here as something to bring on Friday." : "Add \(you.address) to Sender too. Then send yourself the test.")
                Button("Send yourself a test") { open(watch.test()) { testProblem = $0 } }
                    .accessibilityHint("Opens an email to you in your mail app. It goes when you tap Send there")
                    .accessibilityIdentifier("emails-test")
            } else {
                AddRow("Your own email address", text: $yours, addLabel: "Add your address") {
                    guard !yours.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                    testProblem = model.addWatchedSender(yours, isYou: true)
                    if testProblem == nil { yours = "" }
                }
                .plainInput()
            }
            if let testProblem { NoticeRow(testProblem, kind: .problem) }
            HowThisWorksLink("If it doesn't come", paragraphs: EmailWatch.checks)
        } header: {
            SectionHeader("3. Try it")
        } footer: {
            FooterText("It can take a few minutes. The top of this page says when it came.")
        }
        .lookRows()
    }

    /// A tap that opens another app. Nothing goes from Inglenook.
    private func open(_ url: URL?, failed: @escaping (String?) -> Void) {
        failed(nil)
        // A UI test stays in the app.
        guard let url, !model.isUITest else { return }
        Task {
            if !(await SystemHandOff.open(url)) { failed("Nothing on this device could open that.") }
        }
    }
}

// MARK: The ways to it

/// A row that opens the guide. Shortcuts has an Email automation on iPhone and iPad only.
struct EmailsThatMatterLink: View {
    var body: some View {
        #if os(iOS)
        NavigationLink("Emails that matter") { EmailsThatMatterView() }
            .accessibilityIdentifier("emails-that-matter")
        #endif
    }
}

/// Above Gmail's own sign-in, while nobody is signed in: the simpler way.
struct SimplerThanGmailSection: View {
    var body: some View {
        #if os(iOS)
        Section {
            EmailsThatMatterLink()
        } header: {
            SectionHeader("A simpler way first")
        } footer: {
            FooterText("Have the emails that matter come here by themselves. It works with Gmail and every other account in Apple's Mail app, with no sign-in and nothing sent.")
        }
        .lookRows()
        #endif
    }
}

private struct ReopensEmailGuide: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var isOpen = false

    func body(content: Content) -> some View {
        content
            .navigationDestination(isPresented: $isOpen) { EmailsThatMatterView() }
            .onAppear { if model.savedEmails.guideIsOpen { isOpen = true } }
    }
}

extension View {
    /// On the Settings list: the guide again, if it was on screen when Inglenook locked.
    func reopensEmailGuide() -> some View { modifier(ReopensEmailGuide()) }
}

// MARK: What came

/// On Home, straight under the date, in one line however many there are: emails waiting, and what is left from ones
/// opened. A tap opens them on the Capture sheet.
struct SavedEmailsSection: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door

    var body: some View {
        if let line = EmailThing.homeLine(emails: model.savedEmails.waiting, things: model.savedEmails.things.count) {
            Section {
                Button {
                    model.openSavedEmails()
                    door.sheet = .capture
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(line).foregroundStyle(Color.primary)
                        Text("Emails that matter").font(.footnote).foregroundStyle(Brand.inkMuted)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home-saved-emails")
                .accessibilityHint("Opens them, with each thing to add or skip")
            }
            .lookRows()
        }
    }
}

/// One email on the Capture sheet: who it says it is from, its subject and, a tap away, its words. Gone with the sheet.
struct SavedEmailRow: View {
    @Environment(AppModel.self) private var model
    let email: SavedEmail

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(email.title, systemImage: "envelope").font(.headline)
            Text("From \(email.from)").font(.footnote).foregroundStyle(Brand.inkMuted)
            Text(email.cameAt.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute()))
                .font(.footnote).foregroundStyle(Brand.inkMuted)
        }
        .accessibilityElement(children: .combine)
        // While money is locked no amount shows.
        if !email.body.isEmpty, !(model.moneyIsLocked && email.asksForMoney) {
            DisclosureGroup(email.isLines ? "What was picked out" : "What it says") {
                // Plain text: a link in it is words, and nothing opens.
                Text(verbatim: email.body).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// What Inglenook knows: the list, and when the last one came (rule 6).
struct EmailWatchKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let watch = model.vault.emailWatch
        if watch != .none {
            Section {
                ForEach(watch.senders) { sender in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sender.name)
                        HostRow(host: sender.address).font(.footnote).foregroundStyle(Brand.inkMuted)
                    }
                    .accessibilityElement(children: .combine)
                }
                .onDelete { offsets in offsets.map { watch.senders[$0].id }.forEach { model.removeWatchedSender($0) } }
                if let last = watch.lastCame {
                    ValueRow("Last email came", value: last.formatted(date: .abbreviated, time: .shortened))
                }
                EmailsThatMatterLink()
                Button("Clear", role: .destructive) { model.update { $0.emailWatch = .none } }
                    .accessibilityLabel("Clear the senders")
            } header: {
                SectionHeader("Emails that matter")
            } footer: {
                FooterText("The senders you listed, to copy into Shortcuts, and when the last email came. Never what one says. No AI sees these.")
            }
            .lookRows()
        }
    }
}

#if os(iOS)
/// Apple's own contact picker. It needs no permission, and Inglenook is given only the one address tapped.
private struct ContactEmailPicker: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let onPick: (_ name: String, _ address: String) -> Void

    // The picker is shown over an empty controller: put straight in a SwiftUI sheet it comes up blank.
    func makeUIViewController(context: Context) -> UIViewController { UIViewController() }

    func updateUIViewController(_ controller: UIViewController, context: Context) {
        context.coordinator.onPick = onPick
        guard isPresented, !context.coordinator.isShowing else { return }
        context.coordinator.isShowing = true
        let picker = CNContactPickerViewController()
        picker.displayedPropertyKeys = [CNContactEmailAddressesKey]
        picker.predicateForEnablingContact = NSPredicate(format: "emailAddresses.@count > 0")
        // A tap on a person opens their addresses, rather than handing over the person.
        picker.predicateForSelectionOfContact = NSPredicate(value: false)
        picker.delegate = context.coordinator
        let coordinator = context.coordinator, showing = $isPresented
        Task { @MainActor in
            showing.wrappedValue = false
            controller.present(picker, animated: true) { coordinator.isShowing = false }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, CNContactPickerDelegate {
        var onPick: (_ name: String, _ address: String) -> Void
        var isShowing = false

        init(onPick: @escaping (_ name: String, _ address: String) -> Void) { self.onPick = onPick }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect contactProperty: CNContactProperty) {
            guard let address = contactProperty.value as? String else { return }
            let contact = contactProperty.contact
            let hasName = contact.areKeysAvailable([CNContactFormatter.descriptorForRequiredKeys(for: .fullName)])
            onPick(hasName ? CNContactFormatter.string(from: contact, style: .fullName) ?? "" : "", address)
        }
    }
}
#endif
