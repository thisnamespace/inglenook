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
/// A cloud brain reads it only after you tap Ask and see what goes. Nothing is kept: the text and the
/// drafts go when the sheet closes, and only what you add is written, to Calendar and Reminders (rule 6).
/// Every Add is your own tap, whichever brain found it (rule 4).
struct CaptureView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var drafts: [CaptureDraft] = []
    @State private var photo: PhotosPickerItem?
    @State private var reading = false
    @State private var hasRead = false
    @State private var note: String?
    /// Whether the note says it worked, something fell short, or it failed.
    @State private var noteKind = NoticeRow.Kind.note
    /// What you handed over, in memory only while the sheet is open, for a brain to read.
    @State private var captured = ""
    @State private var readingOnDevice = false
    @State private var askingCloud = false
    /// Which drafts came from which picture, so the original can be offered for deleting once
    /// everything found in it is dealt with (`ScreenshotCleanup`). Memory only.
    @State private var origins: [CaptureOrigin] = []
    /// Photos ids in the offer on screen.
    @State private var offerIDs: [String] = []
    @State private var offering = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    // Before anything is read: what Capture is for, and what it does with a picture.
                    if !hasRead && !reading {
                        EmptyState(title: "Read the dates in a letter",
                                   systemImage: "doc.text.viewfinder",
                                   message: "Inglenook reads a picture or some text on this device and proposes what to add. The picture is never kept.")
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
                } footer: {
                    FooterText("Or drop a picture, text or a link here. Nothing read is kept. Links are never opened: a link goes in the event's notes.")
                }

                if reading {
                    Section { ProgressView("Reading") }
                }

                if readingOnDevice {
                    Section { ProgressView("Apple's on-device brain is reading it") }
                }

                if let note {
                    Section { NoticeRow(note, kind: noteKind) }
                }

                if !drafts.isEmpty {
                    Section {
                        ForEach(drafts) { draft in
                            CaptureDraftRow(draft: draft) { add(draft) } onSkip: { remove(draft) }
                        }
                    } header: {
                        SectionHeader("Found")
                    } footer: {
                        FooterText("Nothing is added until you tap Add. Check each date against the letter.")
                    }
                } else if hasRead && !reading {
                    Section {
                        EmptyState(title: "No dates found", systemImage: "calendar.badge.questionmark",
                                   message: "Inglenook looks for dates such as Friday 9 January or 9/1/2027.")
                    }
                }

                if !captured.isEmpty && model.brain(for: .capture).kind.leavesDevice {
                    askSection
                }
            }
            .navigationTitle("Capture")
            .toolbar { CloseToolbarItem() }
            .dropDestination(for: CaptureItem.self) { items, _ in
                take(items)
                return !items.isEmpty
            }
            // From "Read this in Inglenook", once unlocked.
            .onChange(of: IntentInbox.shared.pendingCapture != nil, initial: true) { _, pending in
                guard pending, let handover = IntentInbox.shared.pendingCapture else { return }
                IntentInbox.shared.pendingCapture = nil
                Task { await readHandover(handover) }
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
            .sheet(isPresented: $askingCloud) {
                CaptureAskSheet(text: captured, brain: model.brain(for: .capture)) { found in merge(found) }
            }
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
                FooterText("You see what goes before anything is sent: \(share.visibility == .full ? "all the text" : "only the lines with a date"), never the picture. What it finds waits for your Add, like the rest.")
            case .failure(let refusal):
                FooterText(refusal.message)
            }
        }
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
        do {
            read(try await CaptureImageText.text(in: data), assetID: assetID)
        } catch {
            hasRead = true
            say(error.localizedDescription, .problem)
        }
    }

    private func readHandover(_ handover: CaptureHandover) async {
        if let text = handover.text { read(text) }
        // Pictures from the share extension: which of the drafts each one gave.
        for piece in IntentInbox.shared.pendingPictures {
            let found = Set(model.captureDrafts(from: piece.text).map(\.id))
            origins.append(CaptureOrigin(pictures: piece.pictures, draftIDs: found))
        }
        IntentInbox.shared.pendingPictures = []
        guard let file = handover.file else { return }
        switch handover.fileKind {
        case .image: await readImage(file)
        case .pdf:
            reading = true
            defer { reading = false }
            do {
                read(try await CapturePDFText.text(in: file))
            } catch {
                hasRead = true
                say(error.localizedDescription, .problem)
            }
        case nil: break
        }
    }

    /// The text stays in memory while the sheet is open, so a brain can read it; it goes when the sheet closes.
    private func read(_ text: String, assetID: String? = nil) {
        note = nil
        hasRead = true
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        captured = String((captured.isEmpty ? text : captured + "\n" + text).prefix(CaptureReader.maxCharacters))
        let found = model.captureDrafts(from: text)
        merge(found)
        var origin: UUID?
        if let assetID {
            let picked = CaptureOrigin(assetIDs: [assetID], draftIDs: Set(found.map(\.id)))
            origins.append(picked)
            origin = picked.id
        }
        if model.captureReadsOnDevice { Task { await readOnDevice(text, origin: origin) } }
    }

    /// Apple's model reads it after plain code, and adds anything plain code missed.
    private func readOnDevice(_ text: String, origin: UUID? = nil) async {
        readingOnDevice = true
        defer {
            readingOnDevice = false
            offerToDelete()
        }
        do {
            let found = try await model.captureDraftsOnDevice(from: text)
            merge(found)
            // What Apple's model found in a picture is the picture's too.
            if let index = origins.firstIndex(where: { $0.id == origin }) {
                origins[index].draftIDs.formUnion(found.map(\.id))
            }
        } catch {
            say("Apple's on-device brain couldn't read it, so these are from Inglenook's own reading. \(error.localizedDescription)", .warning)
        }
    }

    /// Adds drafts not already listed. A plain-code draft and a brain's draft of the same thing match by title and time.
    private func merge(_ found: [CaptureDraft]) {
        hasRead = true
        var known = Set(drafts.map(\.id))
        for draft in found where known.insert(draft.id).inserted {
            drafts.append(draft)
        }
    }

    private func add(_ draft: CaptureDraft) {
        Task {
            let result = await model.addCaptured(draft)
            say(result.message, result.added ? .done : .problem)
            if result.added { remove(draft) }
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
        let ready = ScreenshotCleanup.ready(origins, waiting: Set(drafts.map(\.id)), policy: model.vault.policy)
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

struct CaptureDraftRow: View {
    let draft: CaptureDraft
    let onAdd: () -> Void
    let onSkip: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Label(draft.title, systemImage: draft.kind == .event ? "calendar" : "checklist")
                    .font(.headline)
                Text(when)
                if let person = draft.person {
                    Text("For \(person)").font(.footnote).foregroundStyle(Brand.inkMuted)
                }
                if draft.weekdayDiffers {
                    Label("The text gives a different weekday for this date.", systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                }
                if let link = draft.link, draft.kind == .event {
                    Text("Link for the notes: \(link)").font(.footnote).foregroundStyle(Brand.inkMuted).lineLimit(1)
                }
                Text("From: \(draft.line)").font(.footnote).foregroundStyle(Brand.inkMuted).lineLimit(3)
                if let readBy = draft.readBy {
                    Text("Found by \(BrainKind.inSentence(readBy))").font(.footnote).foregroundStyle(Brand.inkMuted)
                }
            }
            .accessibilityElement(children: .combine)
            ConfirmSkipButtons(confirmTitle: draft.kind == .event ? "Add event" : "Add reminder",
                               onConfirm: onAdd, onSkip: onSkip)
        }
        .padding(.vertical, 6)
    }

    private var when: String {
        let day = draft.start.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
        let prefix = draft.kind == .reminder ? "Due " : ""
        if draft.isAllDay { return prefix + day }
        return prefix + day + ", " + draft.start.formatted(.dateTime.hour().minute())
    }
}
