import InglenookCore
import PhotosUI
import SwiftUI

// Bills and renewals, opened from To do and Today (Michael, 26 Dec 2026). Read only as far as money
// goes: Inglenook isn't connected to a bank, and never pays or moves anything.

/// Bills, subscriptions, the MOT, insurance and passports in one list by date, the next one first.
struct BillsView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: BillForm.Subject?
    @State private var picked: PhotosPickerItem?
    @State private var reading = false
    @State private var found: Found?
    @State private var notice: String?
    @State private var error: String?
    @State private var words = ""
    /// What was typed, where it may have an amount in it, put by when money locks itself and back when it is unlocked.
    @State private var wordsPutBy = ""
    /// Bills AI drafts from words no price or date was found in, here on this screen.
    @State private var drafting = InlineAsk()
    /// The words plain code found no bill in, which may go to AI instead if they say so.
    @State private var unread: String?
    @State private var readingStatement = false
    @State private var moneySheet: MoneySheet?

    /// What was read in a picture, or in what was typed, waiting for the person to choose.
    struct Found: Identifiable {
        let id = UUID()
        let proposals: [DueProposal]
        var typed = false
    }

    var body: some View {
        // Read, so one ticked off leaves the list when its moment is over.
        let _ = model.tickMoments
        let open = model.ticks.listed(model.reminders, now: Date())
        let items = DueRules.items(in: open, extras: model.billNotes)
        let page = BillsPage.build(items, now: Date(), calendar: .current)
        List {
            StatementReminderSection { if model.moneyIsLocked { moneySheet = .unlock } else { readingStatement = true } }
            if !model.remindersOn {
                Section { SourceOffRows(id: .reminders) }
                .lookRows()
            } else if model.systemRefusesReminders {
                Section { SystemRefusedRows(id: .reminders, chooseAgain: false) }
                .lookRows()
            } else {
                if model.moneyLockIsOn { MoneyLockedSection(sheet: $moneySheet) }
                if page.isEmpty {
                    Section {
                        EmptyState(title: "No bills or renewals yet", systemImage: "calendar.badge.clock",
                                   message: "Add what is due and when: Council tax, the MOT, a passport.")
                    }
                    .lookRows()
                }
                if let next = page.next, let due = next.due {
                    Section {
                        Marked(PlaceFace(next)) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(next.title).font(.title2.bold())
                                Text(Bills.when(due, now: Date(), calendar: .current))
                                if let price = next.extras.price { Text(price.text).foregroundStyle(Brand.inkMuted) }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 4)
                        .accessibilityElement(children: .combine)
                    } header: {
                        SectionHeader("Next")
                    }
                    .lookRows()
                }
                ForEach(page.sections) { section in
                    Section {
                        ForEach(section.items) { item in
                            BillRow(item: item, reminder: open.first { $0.id == item.id }) {
                                editing = BillForm.Subject(item: item, reminder: open.first { $0.id == item.id })
                            } onError: { error = $0 }
                        }
                    } header: {
                        SectionHeader(section.title)
                    }
                    .lookRows()
                }
                sums(items)
                typing
                adding
            }
            Section {
                NavigationLink { MoneyMonthsView() } label: { Label("Months and budgets", systemImage: "chart.bar.doc.horizontal") }
                    .accessibilityIdentifier("bills-months")
                NavigationLink { MoneySavingsView() } label: { Label("Where you could save", systemImage: "magnifyingglass") }
                    .accessibilityIdentifier("bills-savings")
            }
            .lookRows()
        }
        .pushedTitle("Bills and renewals")
        .toolbar {
            if model.canWriteReminders {
                Button { editing = BillForm.Subject() } label: { Label("Add a bill or renewal", systemImage: "plus") }
            }
        }
        .refreshable { await model.refreshReminders() }
        .onChange(of: model.moneyIsLocked) { _, locked in
            if locked {
                guard words.contains(where: \.isNumber) else { return }
                (wordsPutBy, words) = (words, "")
            } else if words.isEmpty {
                (words, wordsPutBy) = (wordsPutBy, "")
            }
        }
        .resultBanner($notice)
        .undoesDeletedReminder()
        .undoesTick()
        .sheet(item: $editing) { BillForm(subject: $0).talksInFront() }
        .moneySheet($moneySheet)
        .sheet(isPresented: $readingStatement) {
            StatementView(bills: model.spendingBills).talksInFront()
        }
        .sheet(item: $found) { found in
            FoundBillsView(proposals: found.proposals, typed: found.typed) { added in
                notice = added == 1 ? "Added 1." : "Added \(added)."
            }
            .talksInFront()
        }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            Task { await read(item) }
        }
        .alert("That didn't work", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
        .lookPage()
    }

    @ViewBuilder private func sums(_ items: [DueItem]) -> some View {
        let findings = SubscriptionReview.findings(items)
        let total = Bills.total(items)
        let subscriptions = SubscriptionReview.total(items)
        let shares = SubscriptionReview.shares(items, people: model.vault.profiles.people.map(\.id))
        if total != nil || subscriptions != nil || !findings.isEmpty {
            Section {
                if let total { Text(total) }
                if let subscriptions { Text(subscriptions) }
                // Who each is for, only once one is for someone: all shared says no more than the line above.
                if shares.contains(where: { $0.person != nil }) {
                    ForEach(shares) { share in
                        Text(shareName(share) + ": " + share.text)
                    }
                }
                ForEach(findings) { NoticeRow($0.text) }
            } header: {
                SectionHeader("What it comes to")
            }
            .lookRows()
        }
    }

    /// A sentence read into bills on this device, by plain code: no AI sees a price. Only words it finds
    /// no price or date in may go to AI, and only on a tap.
    @ViewBuilder private var typing: some View {
        if model.canWriteReminders {
            Section {
                TextField("Such as: Netflix £10.99 a month on the 14th, car insurance runs out 3 March", text: $words, axis: .vertical)
                    .lineLimit(1...8)
                    .accessibilityLabel("Bills and renewals to add")
                    .accessibilityIdentifier("bills-words")
                    .hosts(drafting, model: model)
                    .onChange(of: words) { unread = nil }
                Button("Build the list", systemImage: "text.badge.plus", action: build)
                    .disabled(words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("bills-build")
                if let unread {
                    NoticeRow("Inglenook found no price or date in that. Name each one with either, such as council tax £180 on the 1st.", kind: .warning)
                    if model.brainAvailable(for: .ask), let prompt = AskToBuild.bills.prompt(unread) {
                        Button("Ask AI instead", systemImage: "sparkles") { drafting.start(prompt, for: .ask, model: model) }
                            .disabled(drafting.isWorking)
                    }
                }
                InlineAskRows(ask: drafting)
            } header: {
                SectionHeader("Say them all at once")
            } footer: {
                FooterText("Type or dictate as many as you like. They are read on this device, without AI, and you check them before any is added.")
            }
            .lookRows()
        }
    }

    private func build() {
        let proposals = BillsTyped.read(words, now: Date(), calendar: .current)
        guard !proposals.isEmpty else { return unread = words }
        words = ""
        found = Found(proposals: proposals, typed: true)
    }

    /// The person's name, or "Shared" for the household's.
    private func shareName(_ share: SubscriptionShare) -> String {
        share.person.flatMap { model.vault.profiles.profile($0)?.name } ?? "Shared"
    }

    private var adding: some View {
        Section {
            if model.canWriteReminders {
                Button("Add a bill or renewal", systemImage: "plus") { editing = BillForm.Subject() }
                if model.captureOn {
                    // A letter, or a phone's own list of subscriptions.
                    PhotosPicker(selection: $picked, matching: .images) {
                        Label(reading ? "Reading the picture" : "Read from a photo or screenshot", systemImage: "text.viewfinder")
                    }
                    .disabled(reading)
                }
            } else {
                AllowWritingRows(id: .reminders)
            }
            // A file handed over, as Capture reads one: read on the device and dropped when its sheet
            // closes, with nothing sent, and only what the person says is kept. While money is locked its sheet asks
            // for it to be unlocked first.
            ReadStatementRows(what: "Reading a statement, a letter or a screenshot") { readingStatement = true }
        } footer: {
            FooterText("Inglenook isn't connected to your bank, so it only knows what you add here"
                + (model.captureOn ? ", or what it reads on this device from a letter, your phone's list of subscriptions or a statement you share." : ".")
                + " Dates are kept in a Reminders list called \(DueList.renewals.title), which you can share. Prices stay in Inglenook, and no AI sees them.")
        }
        .lookRows()
    }

    private func read(_ item: PhotosPickerItem) async {
        reading = true
        defer { reading = false }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw CaptureImageText.Failure.noText }
            guard data.count <= CaptureHandover.maxFileBytes else { return error = CaptureHandover.Problem.tooLarge.message }
            let proposals = DueReader.read(try await CaptureImageText.text(in: data), now: Date(), calendar: .current)
                .filter { $0.kind.list == .renewals }
            if proposals.isEmpty {
                error = "Inglenook found no renewal or billing date in that picture. Add it by hand."
            } else {
                found = Found(proposals: proposals)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// One bill: a circle to tick it off, then what, when, how much and who for. A tap opens it.
private struct BillRow: View {
    @Environment(AppModel.self) private var model
    let item: DueItem
    let reminder: FamilyReminder?
    let open: () -> Void
    let onError: (String) -> Void
    @State private var confirmingDelete = false
    @State private var trip: String?

    private var isTicked: Bool { model.ticks.isTicked(item.id) }

    /// "£9.99 a month · Up from £8.99 a month · Sam"
    private var detail: String {
        var parts: [String] = []
        if let price = item.extras.price { parts.append(price.text) }
        if let rise = Bills.rise(item.extras) { parts.append(rise) }
        parts += item.extras.people.compactMap { model.vault.profiles.profile($0)?.name }
        if Bills.comparesFirst(item.extras) { parts.append("Compare prices first") }
        return parts.joined(separator: " · ")
    }

    private var words: some View {
        Marked(PlaceFace(item)) { lines }.contentShape(Rectangle())
    }

    private var lines: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.title)
            Text(item.due.map { Bills.when($0, now: Date(), calendar: .current) } ?? "No date yet, so it can't remind you")
                .foregroundStyle(Brand.inkMuted)
            if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(Brand.inkMuted) }
            if let trip {
                Label(trip, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Brand.emberInk)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            if let reminder {
                Button {
                    if isTicked { model.undoTick(item.id) } else { model.tick(reminder) }
                } label: {
                    Image(systemName: isTicked ? "checkmark.circle.fill" : "circle").imageScale(.large)
                }
                .buttonStyle(.borderless)
                .disabled(!model.canWriteReminders)
                .sensoryFeedback(trigger: isTicked) { _, done in done ? .success : nil }
                .accessibilityLabel(isTicked ? "Mark \(item.title) as not done" : "Mark \(item.title) as done")
            }
            // A row that can't be changed is plain words, never a greyed-out button: it is there to be read.
            if model.canWriteReminders {
                Button(action: open) { words }.buttonStyle(.plain)
                    .accessibilityHint("Opens it to change")
            } else {
                words
            }
        }
        .swipeActions(allowsFullSwipe: false) {
            if model.canWriteReminders, reminder != nil {
                Button("Delete") { confirmingDelete = true }.tint(.red)
            }
        }
        .confirmationDialog("Delete \(item.title)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                guard let reminder else { return }
                do { try model.deleteReminder(reminder) } catch { onError(error.localizedDescription) }
            }
        } message: {
            Text("It goes from Reminders on every device that shares the list, with any repeats, and its price goes from Inglenook. This doesn't cancel the bill itself.")
        }
        .task(id: item) { trip = model.passportWarning(for: item) }
    }
}

/// Adding a bill or renewal, or changing one.
struct BillForm: View {
    struct Subject: Identifiable {
        let id: String
        var item: DueItem?
        var reminder: FamilyReminder?
        /// A payment found on a statement, to say what it is.
        var found: RegularPayment?
        /// What an email said, filled in to check. With an item, it is a change to that one.
        var email: EmailThing?

        init(item: DueItem? = nil, reminder: FamilyReminder? = nil, found: RegularPayment? = nil, email: EmailThing? = nil) {
            self.item = item
            self.reminder = reminder
            self.found = found
            self.email = email
            id = item?.id ?? found?.id ?? email?.id.uuidString ?? "new"
        }
    }

    private struct Fields: Equatable {
        var kind: DueKind
        var title: String
        var hasDate: Bool
        var due: Date
        var price: String
        var period: BillingPeriod
        /// Nil follows the kind.
        var leadDays: Int?
        var compareFirst: Bool?
        var people: Set<UUID>
    }

    static let kinds = DueKind.allCases.filter { $0.list == .renewals }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let subject: Subject
    /// Told once it is saved, as Capture takes its card off the list.
    private let onSaved: (() -> Void)?
    private let opened: Fields
    @State private var fields: Fields
    @State private var error: String?
    @State private var confirmingDiscard = false
    @State private var moneySheet: MoneySheet?
    /// Money was open while this was: a price in it then goes out of sight when money locks itself.
    @State private var wasOpen = false

    init(subject: Subject, onSaved: (() -> Void)? = nil) {
        self.subject = subject
        self.onSaved = onSaved
        let extras = subject.item?.extras, found = subject.found
        var start = Fields(
            kind: extras?.kind ?? (found?.isByArrangement == false ? .subscription : .bill), title: subject.item?.title ?? found?.suggestedName ?? "",
            hasDate: subject.item.map { $0.due != nil } ?? true,
            due: subject.item?.due ?? found?.next.date(in: .current) ?? Calendar.current.startOfDay(for: Date()),
            price: (extras?.price ?? found?.price).map { String(Price.pounds($0.pence).dropFirst()) } ?? "",
            period: (extras?.price ?? found?.price)?.period ?? .monthly, leadDays: extras?.leadDays, compareFirst: extras?.compareFirst,
            people: Set(extras?.people ?? []))
        if let email = subject.email {
            if subject.item == nil {
                start.kind = email.dueKind ?? .bill
                start.title = email.title
                // A day that couldn't be read is left for the person.
                start.hasDate = email.day != nil
            }
            if let day = email.day {
                start.hasDate = true
                start.due = day
            }
            // A bill that is there says how often it is paid. One whose price is out of sight keeps it.
            if let pence = email.pence, let period = email.price?.period ?? extras?.price?.period {
                start.price = String(Price.pounds(pence).dropFirst())
                start.period = email.period ?? extras?.price?.period ?? period
            }
        }
        opened = start
        _fields = State(initialValue: start)
    }

    private var name: String { fields.title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var typedPrice: String { fields.price.trimmingCharacters(in: .whitespaces) }
    /// A bill already there or on a statement, or a price typed before money locked itself. One typed for a new bill
    /// while money is locked shows, and is put behind the lock when it is saved.
    private var priceIsLocked: Bool { model.moneyIsLocked && (subject.item != nil || subject.found != nil || wasOpen) }
    private var priceIsWrong: Bool { !typedPrice.isEmpty && Bills.pence(from: typedPrice) == nil }

    private var extras: DueExtras {
        var extras = subject.item?.extras ?? DueExtras(kind: fields.kind)
        extras.kind = fields.kind
        // So the next statement's payment is known to be this.
        if let found = subject.found { extras.onStatement = found.key }
        extras.leadDays = fields.leadDays
        extras.compareFirst = fields.compareFirst
        // In the profiles' own order, so saving again changes nothing.
        extras.people = model.vault.profiles.people.map(\.id).filter(fields.people.contains)
        return Bills.priced(extras, Bills.pence(from: typedPrice).map { Price(pence: $0, period: fields.period) })
    }

    var body: some View {
        NavigationStack {
            Form {
                if let found = subject.found {
                    Section {
                        Marked(PlaceFace(payee: found.payee)) { Text(found.place).font(.headline) }
                        if !priceIsLocked { Text(found.text).foregroundStyle(Brand.inkMuted) }
                    } header: {
                        SectionHeader("On your statement")
                    } footer: {
                        FooterText(found.isVague
                            ? "Type what this one is, such as iCloud storage. Your receipts, or Subscriptions in your phone's Settings, will say."
                            : "Change the name to whatever you call it.")
                    }
                    .lookRows()
                }
                if let email = subject.email {
                    Section {
                        NoticeRow("From an email. Check the day and the amount against it.")
                        if !priceIsLocked, fields.price.isEmpty, let note = email.amountNote { NoticeRow(note) }
                        NoticeRow(EmailScrub.caution, kind: .warning)
                    }
                    .lookRows()
                }
                Section {
                    Picker("Kind", selection: $fields.kind) {
                        ForEach(Self.kinds) { Text($0.label).tag($0) }
                    }
                    TextField("Such as Council tax", text: $fields.title, axis: .vertical)
                        .accessibilityLabel("Name")
                    Toggle("Date", isOn: $fields.hasDate)
                    if fields.hasDate {
                        DatePicker(dateLabel, selection: $fields.due, displayedComponents: .date)
                    }
                } footer: {
                    if fields.kind == .passport || fields.kind == .renewal {
                        FooterText("Once you've renewed it, change this date to the new one.")
                    }
                }
                .lookRows()

                if priceIsLocked {
                    Section {
                        Label("The price is locked, and stays as it is", systemImage: "lock")
                        Button("Unlock to see it or change it", systemImage: "lock.open") { moneySheet = .unlock }
                            .accessibilityIdentifier("bill-unlock-price")
                    }
                    .lookRows()
                } else {
                Section {
                    TextField("Such as 9.99", text: $fields.price)
                        .accessibilityLabel("Price in pounds")
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        .numberPadDone()
                        #endif
                    Picker("Paid", selection: $fields.period) {
                        ForEach(BillingPeriod.allCases) { Text($0.label).tag($0) }
                    }
                    if priceIsWrong { NoticeRow("Type an amount such as 9.99.", kind: .warning) }
                } header: {
                    SectionHeader("Price in pounds")
                } footer: {
                    FooterText(repeatLine + (model.moneyIsLocked ? " Money is locked, so the price won't show until you unlock it." : ""))
                }
                .lookRows()
                }

                Section {
                    Stepper(value: Binding(get: { fields.leadDays ?? fields.kind.leadDays },
                                           set: { fields.leadDays = $0 == fields.kind.leadDays ? nil : $0 }), in: 0...180) {
                        Text("Notice: " + noticeWords)
                    }
                    Toggle("Compare prices first", isOn: Binding(
                        get: { fields.compareFirst ?? (fields.kind == .insurance) },
                        set: { fields.compareFirst = $0 == (fields.kind == .insurance) ? nil : $0 }))
                } footer: {
                    FooterText("It shows on Home and the Board from then. "
                        + (model.vault.nudges.bills ? "A notification comes that morning." : "For a notification too, turn on Bills and renewals in Settings, Briefing."))
                }
                .lookRows()

                if !model.vault.profiles.people.isEmpty {
                    Section {
                        ForEach(model.vault.profiles.people) { person in
                            Toggle(person.name, isOn: Binding(
                                get: { fields.people.contains(person.id) },
                                set: { on in if on { fields.people.insert(person.id) } else { fields.people.remove(person.id) } }))
                        }
                    } header: {
                        SectionHeader("Who it's for")
                    } footer: {
                        FooterText("Leave everyone off for the whole household.")
                    }
                    .lookRows()
                }

                if let error {
                    Section { NoticeRow(error, kind: .problem) }
                    .lookRows()
                }
            }
            .lookPage()
            .navigationTitle(subject.found != nil ? "What is this?" : subject.item == nil ? "New bill or renewal" : "Bill or renewal")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    DiscardingCancelButton(hasChanges: fields != opened, isAsking: $confirmingDiscard) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(subject.item == nil ? "Add" : "Save", action: save)
                        .disabled(name.isEmpty || priceIsWrong || !model.canWriteReminders)
                }
            }
            .asksBeforeDiscarding(fields != opened, isAsking: $confirmingDiscard) { dismiss() }
            .onAppear { if !model.moneyIsLocked { wasOpen = true } }
            .moneySheet($moneySheet)
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 480)
        #endif
    }

    private var dateLabel: String {
        switch fields.kind {
        case .bill: "Due"
        case .subscription: "Renews"
        case .trial: "Ends"
        default: "Runs out"
        }
    }

    private var noticeWords: String {
        switch fields.leadDays ?? fields.kind.leadDays {
        case 0: "on the day"
        case 1: "1 day before"
        case let days: "\(days) days before"
        }
    }

    /// What ticking it off does, which follows how often it comes round.
    private var repeatLine: String {
        guard fields.hasDate else { return "Leave it empty if you don't know it." }
        let repeats = DueRules.repeats(for: extras)
        return repeats == .never
            ? "Leave it empty if you don't know it. With no price, a bill or subscription doesn't repeat."
            : "Repeats \(repeats.label.lowercased()): tick it off and the next one takes its place."
    }

    private func save() {
        do {
            try model.saveBill(title: name, due: fields.hasDate ? fields.due : nil, extras: extras, changing: subject.reminder)
            onSaved?()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// What a picture held: each one with the line it came from, to check, then added on one tap.
private struct FoundBillsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let proposals: [DueProposal]
    /// Typed or dictated, and not read from a picture.
    var typed = false
    let onAdded: (Int) -> Void
    @State private var left: Set<DueProposal.ID> = []
    @State private var done: Set<DueProposal.ID> = []
    @State private var error: String?

    private var chosen: [DueProposal] { proposals.filter { !left.contains($0.id) && !done.contains($0.id) } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(proposals.filter { !done.contains($0.id) }) { proposal in
                        Toggle(isOn: Binding(
                            get: { !left.contains(proposal.id) },
                            set: { on in if on { left.remove(proposal.id) } else { left.insert(proposal.id) } })) {
                            Marked(PlaceFace(kind: proposal.kind, names: [proposal.title])) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(proposal.title)
                                    Text(line(proposal)).foregroundStyle(Brand.inkMuted)
                                    Text("Read from: \(proposal.from)").font(.footnote).foregroundStyle(Brand.inkMuted)
                                }
                            }
                        }
                    }
                } footer: {
                    FooterText(typed ? "Check each date and price. You can change them once they're added."
                        : "Check each date and price against the picture. You can change them once they're added. The picture was read on this device and isn't kept.")
                }
                .lookRows()
                if let error {
                    Section { NoticeRow(error, kind: .problem) }
                    .lookRows()
                }
            }
            .lookPage()
            .coversMoney(fromTheStart: false)
            .navigationTitle(typed ? "Check these" : "Found in the picture")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add \(chosen.count)", action: add).disabled(chosen.isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 400)
        #endif
    }

    private func line(_ proposal: DueProposal) -> String {
        let when = proposal.due.map { Bills.when($0, now: Date(), calendar: .current) }
        return [proposal.kind.label, when, proposal.extras.price?.text].compactMap { $0 }.joined(separator: " · ")
    }

    private func add() {
        for proposal in chosen {
            do {
                try model.saveBill(title: proposal.title, due: proposal.due, extras: proposal.extras)
                done.insert(proposal.id)
            } catch {
                // Those already added stay added, and leave the list, so Add again never adds one twice.
                return self.error = "\(proposal.title) wasn't added. \(error.localizedDescription)"
            }
        }
        onAdded(done.count)
        dismiss()
    }
}

/// On Today: what is inside its notice, with no amounts. A tap opens the list.
struct BillsTodaySection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let _ = model.tickMoments
        let lines = model.billsComingUp
        StatementReminderSection()
        if !lines.isEmpty {
            Section {
                ForEach(lines.prefix(3)) { line in
                    NavigationLink { BillsView() } label: {
                        Marked(PlaceFace(kind: line.kind, names: [line.text])) { Text(line.text) }
                    }
                }
                if lines.count > 3 {
                    NavigationLink("And \(lines.count - 3) more") { BillsView() }
                }
            } header: {
                SectionHeader("Coming up")
            }
            .lookRows()
        }
    }
}

/// Settings, What Inglenook knows: Inglenook's own note on each bill or renewal, to clear (rule 6).
struct BillsKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let notes = model.billNotes.sorted { $0.key < $1.key }
        if !notes.isEmpty {
            Section {
                ForEach(notes, id: \.key) { key, note in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.reminders.first { $0.noteKey == key || $0.id == key }?.title ?? note.kind.label)
                        Text([note.kind.label, note.price?.text].compactMap { $0 }.joined(separator: ", "))
                            .font(.footnote)
                            .foregroundStyle(Brand.inkMuted)
                    }
                    .accessibilityElement(children: .combine)
                }
                .onDelete { offsets in
                    let keys = offsets.map { notes[$0].key }
                    model.update { vault in keys.forEach { vault.due[$0] = nil } }
                }
            } header: {
                SectionHeader("Bills and renewals")
            } footer: {
                FooterText((model.moneyIsLocked ? "Prices are behind the money lock. Unlock it in Bills and renewals to see them. " : "")
                    + "The kind, price, notice and who it's for. Names and dates stay in Reminders. No AI sees these. Deleting one here clears its price and leaves the reminder.")
            }
            .lookRows()
        }
    }
}
