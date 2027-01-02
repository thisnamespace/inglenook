import CoreTransferable
import InglenookCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Something dropped on the Capture sheet: a picture, a link or some text.
enum CaptureItem: Transferable {
    case text(String)
    case image(Data)

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .image) { CaptureItem.image($0) }
        // Only the link's text is kept. It is never opened (rule 1).
        ProxyRepresentation(importing: { (url: URL) in CaptureItem.text(url.isFileURL ? "" : url.absoluteString) })
        ProxyRepresentation(importing: { (text: String) in CaptureItem.text(text) })
    }
}

/// Paste, pick or drop a school letter, a screenshot or some text, and Inglenook proposes the events
/// and reminders in it. Plain code reads the dates, then Apple's model too when it's the chosen brain.
/// A cloud brain reads it only after you tap Ask and see what goes. The text goes when the sheet
/// closes; the drafts too, except across a lock, when they wait in the vault (`KeptCapture`, rule 6).
/// Everything found is on one list, each with the line it came from and a tick, and one tap adds what is ticked, with one Undo
/// (agreed 2 Jan 2027, rule 4). Anything unclear starts unticked, and one that would change an event already in the
/// calendar keeps a button of its own, which opens the form filled in. A line that looks like
/// a one-time code is left out, with why, and Read it anyway (`SecurityCodes`).
struct CaptureView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The drafts and form put back after a lock.
    private let resuming: ReopenedCapture?

    @State private var drafts: [CaptureDraft]
    /// The drafts Add will take, by id, and those the person has ticked or unticked themselves.
    @State private var ticked: Set<String>
    @State private var touched: Set<String> = []
    /// What each dated one is about in the calendar already, by the draft's id.
    @State private var matches: [String: EventMatch] = [:]
    @State private var scanning = false
    @State private var choosingFile = false
    @State private var giftSheet: GiftsView.DraftSheet?

    /// Read by plain code from what is on the sheet, and gone with it unless you keep it.
    private var giftFound: GiftDraft? {
        captured.isEmpty ? nil : GiftSentence.found(in: captured, book: model.vault.gifts)
    }
    /// A form opened from here before a lock, of a kind with no part of its own in the kept place.
    @State private var keptForm: KeptFormOverCapture?
    @State private var typedIsBack = false
    @State private var photo: PhotosPickerItem?
    @State private var reading = false
    @State private var hasRead = false
    @State private var note: String?
    /// Whether the note says it worked, something fell short, or it failed.
    @State private var noteKind = NoticeRow.Kind.note
    /// What you handed over, in memory only while the sheet is open, for a brain to read.
    @State private var captured = ""
    @State private var cleaning = false
    @State private var readingOnDevice = false
    @State private var askingCloud = false
    /// Which drafts came from which picture, so the original can be offered for deleting once
    /// everything found in it is dealt with (`ScreenshotCleanup`). Memory only.
    @State private var origins: [CaptureOrigin] = []
    /// Photos ids in the offer on screen.
    @State private var offerIDs: [String] = []
    @State private var offering = false
    /// The id of every draft that has been on the sheet, so a picture is offered for deleting only
    /// when everything found in it was shown.
    @State private var shown: Set<String> = []
    /// How many lines were left out as security codes, to say why.
    @State private var leftOut = 0
    /// What was read with lines left out, in memory only while the sheet is open, for Read it anyway.
    @State private var heldBack: [HeldBack] = []
    /// Pictures shared to Inglenook, by their fingerprints, to pin one at home (`CapturePinSection`).
    @State private var shared: [CapturePicture] = []
    /// The event or reminder form Add opened, over the sheet.
    @State private var form: CaptureForm?
    @State private var watch = AwayWatch()
    /// What a lock kept from emails is on show again, so it isn't put back twice.
    @State private var thingsAreBack = false

    init(resuming: ReopenedCapture? = nil) {
        self.resuming = resuming
        let drafts = resuming?.capture.drafts ?? []
        _drafts = State(initialValue: drafts)
        _hasRead = State(initialValue: !drafts.isEmpty)
        let unticked = resuming?.capture.unticked
        _ticked = State(initialValue: Set(drafts.filter { draft in
            unticked.map { !$0.contains(draft.id) } ?? (CaptureTicks.reason(draft, now: Date(), calendar: .current) == nil)
        }.map(\.id)))
        // What was chosen before the lock stays chosen.
        _touched = State(initialValue: unticked == nil ? [] : Set(drafts.map(\.id)))
        _shown = State(initialValue: Set(drafts.map(\.id)))
    }

    var body: some View {
        NavigationStack {
            List {
                // Apart from `captured`, so nothing in an email is offered to an AI off this device.
                EmailThingsSections(onForm: { thing, kind in form = CaptureForm(draftID: thing.id.uuidString, kind: kind) }, onSay: say)

                Section {
                    // Before anything is read: what Capture is for, and what it does with a picture.
                    if !hasRead && !reading && model.savedEmails.isEmpty {
                        EmptyState(title: "Add what a letter asks for",
                                   systemImage: "doc.text.viewfinder",
                                   message: "Inglenook reads a picture, a PDF or some text on this device, and lists the dates, jobs and shopping in it. The picture is never kept.")
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    }
                    // The two ways in, as the system's own buttons. Side by side, or one under the
                    // other at the largest text sizes.
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
                    layout {
                        PasteButton(payloadType: String.self) { strings in
                            let text = strings.joined(separator: "\n")
                            Task { @MainActor in read(text) }
                        }
                        .buttonBorderShape(.capsule)
                        // Words only: a list button with a symbol fails the audit at large sizes.
                        // With the library, so a picked photo carries its Photos id.
                        PhotosPicker(selection: $photo, matching: .images, photoLibrary: .shared()) {
                            Text("Choose photo")
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                    }
                    .controlSize(.large)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    #if os(iOS)
                    if PageScanner.canScan { Button("Scan a letter") { scanning = true } }
                    #endif
                    Button("Choose a file") { choosingFile = true }
                } footer: {
                    FooterText("Nothing read is kept, and links are never opened.")
                }
                .lookRows()

                if let missed = QuietInbox.missedLine(model.quietMissed) { Section { NoticeRow(missed, kind: .warning) }
                .lookRows() }
                if model.quietWaiting > 0 {
                    Section {
                        Button(model.quietWaiting == 1 ? "Read 1 more" : "Read \(model.quietWaiting) more") { model.syncCaptureInbox() }
                    } footer: {
                        FooterText("Saved by a shortcut, and still sealed.")
                    }
                    .lookRows()
                }

                if model.savedEmails.waiting > 0 {
                    Section {
                        Button(model.savedEmails.waiting == 1 ? "Read 1 email" : "Read \(model.savedEmails.waiting) emails") { model.openSavedEmails() }
                    } footer: {
                        FooterText("Handed over by Shortcuts, and still sealed.")
                    }
                    .lookRows()
                }

                SavedDetailsWaitingSection()

                if reading {
                    Section { ProgressView("Reading") }
                    .lookRows()
                }

                if readingOnDevice {
                    Section { ProgressView("Apple's on-device AI is reading it") }
                    .lookRows()
                }

                if let note {
                    Section { NoticeRow(note, kind: noteKind) }
                    .lookRows()
                }

                if hasRead { CapturePinSection(shared: shared) }

                if leftOut > 0 {
                    Section {
                        NoticeRow(SecurityCodes.why(leftOut) + (heldBack.isEmpty ? " To read it anyway, paste it here." : ""),
                                  kind: .note)
                        if !heldBack.isEmpty {
                            Button(SecurityCodes.readAnyway) { readAnyway() }
                        }
                    }
                    .lookRows()
                }

                if hasRead, !captured.isEmpty {
                    Section {
                        Button("Clean it for Claude") { cleaning = true }
                    } footer: {
                        FooterText("Swaps names and contact details for labels, on this device.")
                    }
                    .lookRows()
                }

                if hasRead, drafts.isEmpty { DishListFoundSection(text: captured) }

                if hasRead, let gift = giftFound {
                    Section {
                        Text("Sounds like a gift idea: \(gift.what)" + (gift.who.isEmpty ? "" : ", for \(gift.who)")).fixedSize(horizontal: false, vertical: true)
                        Button("Keep it as a gift idea") { giftSheet = GiftsView.DraftSheet(draft: gift) }
                    } footer: {
                        FooterText("Gift ideas are only for you, and no AI sees them.")
                    }
                    .lookRows()
                }

                if !drafts.isEmpty {
                    Section {
                        ForEach(drafts) { draft in
                            CaptureDraftRow(draft: draft, tick: isOnItsOwn(draft) ? nil : ticked.contains(draft.id), why: reason(draft)) { tap(draft) } onOpen: { seed in
                                form = CaptureForm(draftID: draft.id, kind: .event(seed))
                            } onReminder: { addReminder(draft) } onSkip: { remove(draft) }
                        }
                    } header: {
                        SectionHeader("Found")
                    } footer: {
                        FooterText("Nothing is added until you tap Add. Check each date against the letter.")
                    }
                    .lookRows()
                    Section {
                        if !toAdd.isEmpty {
                            Button(action: addAll) { Text(CaptureTicks.addTitle(toAdd.count)).frame(maxWidth: .infinity) }
                                .buttonStyle(.tile)
                                .controlSize(.large)
                                .buttonBorderShape(.capsule)
                                .listRowBackground(Color.clear)
                                .accessibilityIdentifier("capture-add-all")
                        }
                        Button(toAdd.isEmpty ? "Skip these" : "Skip all of it") { skipAll() }
                            .frame(maxWidth: .infinity)
                            .listRowBackground(Color.clear)
                    }
                    .lookRows()
                } else if hasRead && !reading {
                    Section {
                        EmptyState(title: "Nothing left to add", systemImage: "calendar.badge.questionmark",
                                   message: "Inglenook looks for dates such as Friday 9 January or 9/1/2027, things to do, such as Please sign the form, and shopping.")
                    }
                    .lookRows()
                }

                if !captured.isEmpty && model.brain(for: .capture).kind.leavesDevice {
                    askSection
                }
            }
            .navigationTitle("Capture")
            .wayOut(.close)
            .saysWhatHappened()
            // All of them, not only the rows that have been scrolled to.
            .task(id: "\(model.calendarReads)|\(drafts.map(\.id).joined(separator: "|"))") { lookInCalendar() }
            .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.pdf, .image]) { result in
                if case .success(let url) = result { Task { await readFile(url) } }
            }
            #if os(iOS)
            .fullScreenCover(isPresented: $scanning) {
                PageScanner { pages in
                    scanning = false
                    Task { for page in pages { await readImage(page) } }
                }
                .ignoresSafeArea()
            }
            #endif
            .dropDestination(for: CaptureItem.self) { items, _ in
                take(items)
                return !items.isEmpty
            }
            // From "Read this in Inglenook", once unlocked.
            // Said once.
            .onDisappear {
                model.quietMissed = 0
                model.homePins.clear()
            }
            .onChange(of: IntentInbox.shared.pendingCapture != nil, initial: true) { _, pending in
                guard pending, let handover = IntentInbox.shared.pendingCapture else { return }
                IntentInbox.shared.pendingCapture = nil
                Task { await readHandover(handover) }
            }
            // What Siri handed over fills the drafts as it is. It isn't kept in `captured`, so no brain is offered it.
            .onChange(of: model.savedDetails.opened.count, initial: true) { _, count in
                if count > 0 { merge(model.takeOpenedDetails()) }
            }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                photo = nil
                Task { await readPhoto(item) }
            }
            // One offer for every picture dealt with, and nothing moves without this tap (rule 4).
            .confirmationDialog(ScreenshotCleanup.question(offerIDs.count), isPresented: $offering, titleVisibility: .visible) {
                Button(ScreenshotCleanup.confirmTitle(offerIDs.count), role: .destructive) { deleteOffered() }
                Button(ScreenshotCleanup.keepTitle, role: .cancel) { offerIDs = [] }
            } message: {
                Text(ScreenshotCleanup.detail(offerIDs.count))
            }
            .sheet(isPresented: $cleaning) { CleanForClaudeView(text: captured).talksInFront() }
            .sheet(item: $giftSheet) { GiftDraftView(draft: $0.draft).talksInFront() }
            .sheet(isPresented: $askingCloud) {
                CaptureAskSheet(text: captured, brain: model.brain(for: .capture)) { found in merge(found) }
                    .talksInFront()
            }
            // A lock keeps the drafts not yet added or skipped, and which one's form is open
            // (Michael's decision, 26 Dec 2026). The form keeps itself.
            .keepsPlaceOnLock { place in
                // From Home, where it is kept already.
                if let id = resuming?.awayID { return model.leaveAwayLetter(id, drafts, things: model.savedEmails.things) }
                var kept = KeptCapture.keeping(drafts, things: model.savedEmails.things, withAmounts: !model.moneyLockIsOn, formDraftID: form?.draftID)
                kept?.unticked = drafts.map(\.id).filter { !ticked.contains($0) }
                place.capture = kept
            }
            .onAppear { reopenForm() }
            .lookPage()
        }
        .sheet(item: $keptForm) { back in
            KeptFormView(kept: back.form) { if let draft = resuming?.capture.formDraftID { saved(draft) } }.talksInFront()
        }
        // Add's form, over the sheet. Saving it is the tap a capture always waits for (rule 4).
        .sheet(item: $form) { open in
            Group {
                switch open.kind {
                case .event(let seed):
                    EventEditorView(seed: seed, onSaved: { _ in saved(open.draftID) })
                case .keptEvent(let kept):
                    EventEditorView(kept: kept, onSaved: { _ in saved(open.draftID) })
                case .reminder(let seed):
                    ReminderEditorView(seed: seed, onSaved: { saved(open.draftID) })
                case .keptReminder(let kept):
                    ReminderEditorView(kept: kept, onSaved: { saved(open.draftID) })
                case .bill(let subject):
                    BillForm(subject: subject, onSaved: { saved(open.draftID) })
                }
            }
            .talksInFront()
        }
        .waitsWith(watch)
        .onDisappear {
            // Opened from Home: what is left goes back there, and with nothing left it is dealt with.
            if model.state == .unlocked, let id = resuming?.awayID { model.leaveAwayLetter(id, drafts, things: model.savedEmails.things) }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 480)
        #endif
    }

    /// "Ask Claude": shown when a cloud brain is chosen. It opens a sheet showing exactly what goes.
    @ViewBuilder private var askSection: some View {
        let brain = model.brain(for: .capture).kind
        let share = model.captureShare(for: captured)
        Section {
            Button("Ask \(brain.noun)") { askingCloud = true }
                .disabled((try? share.get()) == nil)
        } footer: {
            switch share {
            case .success(let share):
                FooterText("You see what goes before anything is sent: \(share.visibility == .full ? "all the text" : "only the lines with a date"), never the picture. What it finds joins the list, and waits for your Add like the rest.")
            case .failure(let refusal):
                FooterText(refusal.message)
            }
        }
        .lookRows()
    }

    private func take(_ items: [CaptureItem]) {
        var texts: [String] = []
        for item in items {
            switch item {
            case .text(let text): texts.append(text)
            case .image(let data): Task { await readImage(data) }
            }
        }
        if !texts.isEmpty { read(texts.joined(separator: "\n")) }
    }

    private func readPhoto(_ item: PhotosPickerItem) async {
        reading = true
        defer { reading = false }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw CaptureImageText.Failure.noText }
            await readImage(data, assetID: item.itemIdentifier)
        } catch {
            say(error.localizedDescription, .problem)
        }
    }

    /// - Parameter assetID: Photos' own id, when the picture was picked from the library.
    private func readImage(_ data: Data, assetID: String? = nil) async {
        // The same limit as a file handed over by Shortcuts.
        guard data.count <= CaptureHandover.maxFileBytes else {
            hasRead = true
            say(CaptureHandover.Problem.tooLarge.message, .problem)
            return
        }
        reading = true
        defer { reading = false }
        // Kept in memory to pin at home, if this phone may.
        await model.offerPin(data)
        do {
            // Locked or closed meanwhile: what there is to add is on Home.
            guard let text = try await model.readLetter(data, for: watch) else { return }
            read(text, assetID: assetID)
        } catch {
            hasRead = true
            say(error.localizedDescription, .problem)
        }
    }

    private func readHandover(_ handover: CaptureHandover) async {
        // Already screened when it was handed over or shared, so nothing more is left out here.
        // What was left out is gone: the share sheet never seals a line with a code (answer 36).
        leftOut += handover.leftOut
        if let text = handover.text { read(text, screened: true) }
        // Pictures from the share extension: which of the drafts each one gave.
        for piece in IntentInbox.shared.pendingPictures {
            shared += piece.pictures
            let found = model.captureDrafts(from: piece.text, readCodes: true)
            origins.append(CaptureOrigin(pictures: piece.pictures, draftIDs: Set(found.map(\.id)),
                                         complete: ScreenshotCleanup.readInFull(piece.text, found: found.count, readCodes: true)))
        }
        IntentInbox.shared.pendingPictures = []
        guard let file = handover.file else { return }
        switch handover.fileKind {
        case .image: await readImage(file)
        case .pdf: await readPDF(file)
        case nil: break
        }
    }

    private func readPDF(_ file: Data) async {
        reading = true
        defer { reading = false }
        do {
            guard let text = try await model.readLetter(file, isPDF: true, for: watch) else { return }
            read(text)
        } catch {
            hasRead = true
            say(error.localizedDescription, .problem)
        }
    }

    /// A letter saved in Files. Read where it is, and nothing of it is kept.
    private func readFile(_ url: URL) async {
        let mayRead = url.startAccessingSecurityScopedResource()
        defer { if mayRead { url.stopAccessingSecurityScopedResource() } }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= CaptureHandover.maxFileBytes, let data = try? Data(contentsOf: url) else {
            hasRead = true
            say(size > CaptureHandover.maxFileBytes ? CaptureHandover.Problem.tooLarge.message : "Inglenook couldn't open that file.", .problem)
            return
        }
        if UTType(filenameExtension: url.pathExtension)?.conforms(to: .pdf) == true { await readPDF(data) } else { await readImage(data) }
    }

    /// The text stays in memory while the sheet is open, so a brain can read it; it goes when the sheet closes.
    /// A line that looks like a one-time code is left out, and held in memory for Read it anyway.
    /// - Parameters:
    ///   - screened: already screened, or Read it anyway was tapped, so no line is left out.
    private func read(_ text: String, assetID: String? = nil, screened alreadyScreened: Bool = false) {
        note = nil
        hasRead = true
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let screened = alreadyScreened ? SecurityCodes.Screened(text: text, leftOut: 0) : SecurityCodes.screen(text)
        if screened.leftOut > 0 {
            leftOut += screened.leftOut
            heldBack.append(HeldBack(text: text, assetID: assetID))
        }
        let words = screened.isEmpty ? "" : screened.text
        if !words.isEmpty {
            captured = String((captured.isEmpty ? words : captured + "\n" + words).prefix(CaptureReader.maxCharacters))
        }
        let found = words.isEmpty ? [] : model.captureDrafts(from: words, readCodes: true)
        merge(found)
        var origin: UUID?
        if let assetID {
            // Read in full only with no line left out: a picture is offered for deleting only when
            // everything in it was shown.
            let picked = CaptureOrigin(assetIDs: [assetID], draftIDs: Set(found.map(\.id)),
                                       complete: screened.leftOut == 0
                                           && ScreenshotCleanup.readInFull(words, found: found.count, readCodes: true))
            origins.append(picked)
            origin = picked.id
        }
        if model.captureReadsOnDevice, !words.isEmpty { Task { await readOnDevice(words, origin: origin) } }
    }

    /// Read it anyway: the lines left out are read too, from the words still on the sheet.
    private func readAnyway() {
        let held = heldBack
        heldBack = []
        leftOut = 0
        for piece in held {
            // The picture's earlier reading, without those lines, gives way to this one.
            if let assetID = piece.assetID { origins.removeAll { $0.assetIDs == [assetID] } }
            read(piece.text, assetID: piece.assetID, screened: true)
        }
    }

    /// Apple's model reads it after plain code, and adds anything plain code missed.
    private func readOnDevice(_ text: String, origin: UUID? = nil) async {
        readingOnDevice = true
        defer {
            readingOnDevice = false
            offerToDelete()
        }
        do {
            guard let found = try await model.readLetterOnDevice(text, for: watch) else { return }
            merge(found)
            // What Apple's model found in a picture is the picture's too.
            if let index = origins.firstIndex(where: { $0.id == origin }) {
                origins[index].draftIDs.formUnion(found.map(\.id))
            }
        } catch {
            // Not read in full, so its picture isn't offered for deleting.
            if let index = origins.firstIndex(where: { $0.id == origin }) { origins[index].complete = false }
            say("Apple's on-device AI couldn't read it, so these are from Inglenook's own reading. \(error.localizedDescription)", .warning)
        }
    }

    /// Adds drafts not already listed. A plain-code draft and a brain's draft of the same thing match by title and time.
    private func merge(_ found: [CaptureDraft]) {
        hasRead = true
        let new = CaptureTicks.new(found, beside: drafts, in: captured, calendar: .current)
        drafts += new
        ticked.formUnion(new.filter { reason($0) == nil }.map(\.id))
        shown.formUnion(found.map(\.id))
    }

    // MARK: Add all

    /// The ones Add takes, in the order shown.
    private var toAdd: [CaptureDraft] { drafts.filter { ticked.contains($0.id) && !isOnItsOwn($0) } }

    /// It would change an event already in the calendar, so it has a button of its own and no tick.
    private func isOnItsOwn(_ draft: CaptureDraft) -> Bool {
        matches[draft.id].map { !$0.isSettled && $0.event.calendarMayChange } ?? false
    }

    private func reason(_ draft: CaptureDraft) -> CaptureTicks.Reason? {
        CaptureTicks.reason(draft, isIn: matches[draft.id]?.isSettled == true, now: Date(), calendar: .current)
    }

    private func tap(_ draft: CaptureDraft) {
        touched.insert(draft.id)
        if ticked.remove(draft.id) == nil { ticked.insert(draft.id) }
    }

    private func lookInCalendar() {
        matches = drafts.filter(\.isDated).reduce(into: [:]) { found, draft in
            found[draft.id] = model.eventMatching(FoundDay(draft, on: Date(), calendar: .current))
        }
        // Found in the calendar after it was ticked: unticked, unless the person ticked it.
        for draft in drafts where matches[draft.id]?.isSettled == true && !touched.contains(draft.id) { ticked.remove(draft.id) }
    }

    private func addAll() {
        lookInCalendar()
        let adding = toAdd
        guard !adding.isEmpty else { return }
        note = nil
        let added = model.addCaptured(adding)
        if !added.problems.isEmpty { say(added.problems.joined(separator: " "), .problem) }
        guard !added.drafts.isEmpty else { return }
        let ids = Set(added.drafts.map(\.id)), before = drafts
        drafts.removeAll { ids.contains($0.id) }
        ResultDesk.shared.say(added.words, undo: {
            // Back on the list, in their places.
            let left = Set(drafts.map(\.id))
            drafts = before.filter { ids.contains($0.id) || left.contains($0.id) } + drafts.filter { draft in !before.contains { $0.id == draft.id } }
            Task {
                if let problem = await model.takeBack(added) { ResultDesk.shared.say(problem, isProblem: true) }
            }
        }, letGo: {
            // After Undo's time, so that the picture isn't offered for deleting while it is still needed.
            Task { @MainActor in offerToDelete() }
        })
    }

    private func skipAll() {
        drafts = []
        offerToDelete()
    }

    /// Add opens the form filled in. Nothing is added until it is saved there.
    private func addReminder(_ draft: CaptureDraft) {
        form = CaptureForm(draftID: draft.id, kind: .reminder(
            ReminderSeed(person: draft.person, title: draft.reminderTitle, due: draft.isDated ? draft.start : nil, dueHasTime: draft.isDated && !draft.isAllDay)))
    }

    /// The form opened by Add was saved: its draft is done.
    private func saved(_ draftID: String) {
        if let thing = model.savedEmails.things.first(where: { $0.id.uuidString == draftID }) {
            say("Added \(thing.title).", .done)
            return model.savedEmails.finish(thing)
        }
        guard let draft = drafts.first(where: { $0.id == draftID }) else { return }
        say("Added \(draft.title).", .done)
        remove(draft)
    }

    /// After a lock: the form that was open over the sheet opens again, as it was left.
    private func reopenForm() {
        // What emails had in them, back as cards. The emails themselves aren't kept.
        if !thingsAreBack, let things = resuming?.capture.things {
            thingsAreBack = true
            model.savedEmails.things = things
        }
        // A bill or a gift idea opened from here, on what was typed. Once: this comes back from another screen too.
        if case .typed(let typed)? = resuming?.form, !typedIsBack {
            typedIsBack = true
            keptForm = KeptFormOverCapture(form: typed)
            return
        }
        guard form == nil, let resuming, let draftID = resuming.capture.formDraftID else { return }
        switch resuming.form {
        case .event(let kept): form = CaptureForm(draftID: draftID, kind: .keptEvent(kept))
        case .reminder(let kept): form = CaptureForm(draftID: draftID, kind: .keptReminder(kept))
        default: break
        }
    }

    /// What happened, shown in a row under the buttons.
    private func say(_ words: String, _ kind: NoticeRow.Kind) {
        note = words
        noteKind = kind
    }

    private func remove(_ draft: CaptureDraft) {
        drafts.removeAll { $0.id == draft.id }
        offerToDelete()
    }

    /// Once nothing on the sheet waits for Add or Skip, and nothing is still reading, offers once to
    /// delete the pictures dealt with, when Photos is at Read and write and each is certainly the
    /// same picture. Several go in one offer.
    private func offerToDelete() {
        guard drafts.isEmpty, !reading, !readingOnDevice, !offering else { return }
        let ready = ScreenshotCleanup.ready(origins, waiting: Set(drafts.map(\.id)), shown: shown, policy: model.vault.policy)
        guard !ready.isEmpty else { return }
        // Offered once: whatever the answer, these aren't asked about again.
        origins.removeAll { ready.contains($0) }
        Task {
            let matched = await model.photos.certainMatches(ready.flatMap(\.pictures))
            let ids = ScreenshotCleanup.offerable(ready, matched: matched)
            guard !ids.isEmpty else { return }
            offerIDs = ids
            offering = true
        }
    }

    private func deleteOffered() {
        let ids = offerIDs
        offerIDs = []
        Task {
            do {
                say(try await model.photos.delete(ids: ids), .done)
            } catch {
                say(error.localizedDescription, .problem)
            }
        }
    }
}

/// Something read with lines left out as security codes, held in memory for Read it anyway.
private struct HeldBack {
    let text: String
    let assetID: String?
}

private struct KeptFormOverCapture: Identifiable {
    let id = UUID()
    let form: KeptTyped
}

/// The event, reminder or bill form Add opened over the Capture sheet.
struct CaptureForm: Identifiable {
    enum Kind {
        case event(EditorSeed)
        case keptEvent(KeptEvent)
        case reminder(ReminderSeed)
        case keptReminder(KeptReminder)
        /// Something in an email, for Bills and renewals.
        case bill(BillForm.Subject)
    }

    let id = UUID()
    /// The draft it was opened for, taken off the list once the form is saved.
    let draftID: String
    let kind: Kind
}

struct CaptureDraftRow: View {
    let draft: CaptureDraft
    /// Whether it is ticked for Add. Nil for one with buttons of its own, which changes an event already there.
    let tick: Bool?
    /// Why it started unticked.
    let why: CaptureTicks.Reason?
    let onTick: () -> Void
    /// Opens the event form: on a new event, or on one already in the calendar that this is about.
    let onOpen: (EditorSeed) -> Void
    let onReminder: () -> Void
    let onSkip: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let tick {
                Button(action: onTick) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: tick ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(tick ? Color.accentColor : Brand.inkMuted)
                            .accessibilityHidden(true)
                        what.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(tick ? "Ticked" : "Not ticked")
                .accessibilityHint(tick ? "Leaves it out of Add" : "Adds it with the rest")
                .accessibilityIdentifier("capture-found")
            } else {
                what.accessibilityElement(children: .combine)
            }
            if draft.isDated {
                FoundDayActions(found: FoundDay(draft, on: Date(), calendar: .current), draft: draft.eventDraft,
                                onAddReminder: draft.kind == .reminder ? onReminder : nil, isOnList: tick != nil, onOpen: onOpen, onSkip: onSkip)
                // Fields that Siri gave don't say which it is.
                if draft.handedOver == true, draft.kind == .event {
                    Button(action: onReminder) { Text("Add as a reminder").tapHeight() }
                        .buttonStyle(.borderless)
                }
            } else if draft.kind == .reminder {
                Button(action: onReminder) { Text("Change it first").tapHeight() }
                    .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 6)
        .swipeActions { Button("Skip", action: onSkip) }
    }

    /// What it is, when, and where it came from.
    private var what: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(draft.title, systemImage: symbol)
                .font(.headline)
            Text(when)
            if let person = draft.person {
                Text("For \(person)").font(.footnote).foregroundStyle(Brand.inkMuted)
            }
            if let sentBy = draft.sentBy {
                Text("Email from \(sentBy)").font(.footnote).foregroundStyle(Brand.inkMuted)
            }
            if let why {
                Label(why.line, systemImage: "exclamationmark.triangle").font(.footnote)
            }
            if let link = draft.link, draft.kind == .event {
                Text("Link for the notes: \(link)").font(.footnote).foregroundStyle(Brand.inkMuted).lineLimit(1)
            }
            Text("From: \(draft.line)").font(.footnote).foregroundStyle(Brand.inkMuted).lineLimit(3)
            if let readBy = draft.readBy {
                Text("Found by \(BrainKind.inSentence(readBy))").font(.footnote).foregroundStyle(Brand.inkMuted)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var symbol: String {
        switch draft.kind {
        case .event: "calendar"
        case .reminder: "checklist"
        case .shopping: "cart"
        }
    }

    private var when: String {
        guard draft.isDated else { return draft.kind == .shopping ? "For the shopping list" : "No date" }
        let day = draft.start.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
        let prefix = draft.kind == .reminder ? "Due " : ""
        if draft.isAllDay { return prefix + day }
        return prefix + day + ", " + draft.start.formatted(.dateTime.hour().minute())
    }
}

extension CaptureDraftRow {
    /// One off Capture's list, such as from an email: no tick, and buttons of its own.
    init(draft: CaptureDraft, onOpen: @escaping (EditorSeed) -> Void, onReminder: @escaping () -> Void, onSkip: @escaping () -> Void) {
        self.init(draft: draft, tick: nil, why: draft.weekdayDiffers ? .weekdayDiffers : nil, onTick: {}, onOpen: onOpen, onReminder: onReminder, onSkip: onSkip)
    }
}
