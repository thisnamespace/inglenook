import ImageIO
import InglenookCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// Pictures and files by the box: the + menu's ways to add one, what is waiting shown small above the words with a cross,
// the screen that says where they go the first time, and the card under a question that waits for a yes
// (`AppModel+AskFiles.swift`).

/// What can be picked, from the menu.
enum AskPick: Int, Identifiable {
    case camera, photos, file, paste
    var id: Int { rawValue }
}

/// The clipboard's picture. Looking for one asks the person nothing; taking it may, which is iOS's own question.
@MainActor
enum PastedPicture {
    static var isThere: Bool {
        #if os(iOS)
        UIPasteboard.general.hasImages
        #else
        NSPasteboard.general.canReadObject(forClasses: [NSImage.self])
        #endif
    }

    static func data() -> Data? {
        #if os(iOS)
        UIPasteboard.general.image?.jpegData(compressionQuality: 0.9)
        #else
        NSPasteboard.general.data(forType: .png) ?? NSPasteboard.general.data(forType: .tiff)
        #endif
    }
}

/// The pickers, and the first-time screen, for whatever asks them to open.
struct AskPickers: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var pick: AskPick?
    @State private var intro: AskPick?
    @State private var takes = false
    @State private var choosesPhotos = false
    @State private var choosesFile = false
    @State private var chosen: [PhotosPickerItem] = []

    func body(content: Content) -> some View {
        content
            .onChange(of: pick) { _, wanted in
                guard let wanted else { return }
                pick = nil
                if model.vault.policy.allows(.read, on: .askPictures), model.picturesGoToClaude { open(wanted) } else { intro = wanted }
            }
            .sheet(item: $intro) { wanted in
                AskPicturesIntro {
                    intro = nil
                    // Once the sheet has gone, so the picker isn't refused.
                    Task {
                        try? await Task.sleep(for: .milliseconds(600))
                        open(wanted)
                    }
                }
                .talksInFront()
            }
            .photosPicker(isPresented: $choosesPhotos, selection: $chosen,
                          maxSelectionCount: max(AskAttachments.maxPictures - model.askFiles.files.count, 1), matching: .images)
            .onChange(of: chosen) { _, items in
                guard !items.isEmpty else { return }
                chosen = []
                Task {
                    for item in items {
                        if let photo = try? await item.loadTransferable(type: Data.self) {
                            await model.addAskPicture(photo)
                        } else {
                            model.askFiles.note = AskAttachments.unreadable
                        }
                    }
                }
            }
            .fileImporter(isPresented: $choosesFile, allowedContentTypes: [.pdf, .plainText]) { result in
                guard case .success(let url) = result else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                guard size <= AskAttachments.maxBytes else {
                    model.askFiles.note = AskAttachments.tooBig
                    return
                }
                guard let data = try? Data(contentsOf: url) else {
                    model.askFiles.note = AskAttachments.unreadable
                    return
                }
                let name = url.lastPathComponent
                Task { await model.addAskFile(data, name: name) }
            }
            #if os(iOS)
            .fullScreenCover(isPresented: $takes) {
                PhotoTaker { photo in
                    takes = false
                    if let photo { Task { await model.addAskPicture(photo) } }
                }
                .ignoresSafeArea()
            }
            #endif
    }

    private func open(_ wanted: AskPick) {
        guard model.mayAddAskFile() else { return }
        switch wanted {
        case .camera: takes = true
        case .photos: choosesPhotos = true
        case .file: choosesFile = true
        case .paste:
            guard let photo = PastedPicture.data() else { return }
            Task { await model.addAskPicture(photo) }
        }
    }
}

/// Said once, before the first picture: where they go, with the one switch.
private struct AskPicturesIntro: View {
    @Environment(AppModel.self) private var model
    let carryOn: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Pictures you ask about", isOn: Binding(
                        get: { model.vault.policy.allows(.read, on: .askPictures) },
                        set: { on in Task { await model.setAskPictures(on) } }))
                        .accessibilityIdentifier("ask-pictures-switch")
                    AddressRow("Goes to", address: EverydayRequest.host)
                } footer: {
                    FooterText("A photo, PDF or text file you attach goes to Claude, made by Anthropic, when you send your question. It asks first about a face, a page of writing or a file. Inglenook never keeps it, and nothing of your family's goes with it.")
                }
                .lookRows()
                if model.vault.policy.allows(.read, on: .askPictures) {
                    Section {
                        if model.picturesGoToClaude {
                            Button("Continue", action: carryOn)
                                .accessibilityIdentifier("ask-pictures-continue")
                        } else {
                            Text(AskAttachments.notClaude)
                            NavigationLink("Choose Claude or add a key") { BrainSettingsView() }
                        }
                    }
                    .lookRows()
                }
            }
            .lookPage()
            .navigationTitle("Pictures you ask about")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(.cancel(hasChanges: false))
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 420)
        #endif
    }
}

/// What is waiting to go, above the words.
struct AskFilesTray: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var cropping: Cropping?
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 56

    private struct Cropping: Identifiable {
        let id: UUID
        let whole: FoodPhotoOnDevice.Drawn
    }

    var body: some View {
        let desk = model.askFiles
        if !desk.files.isEmpty || desk.busy > 0 || desk.note != nil {
            VStack(alignment: .leading, spacing: 6) {
                if !desk.files.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(desk.files) { file in item(file) }
                        }
                    }
                }
                if desk.busy > 0 { ThinkingRow(words: "Checking it on this device", saysWhenSlow: false) }
                ForEach(lines, id: \.self) { line in
                    Text(line)
                        .font(.footnote)
                        .foregroundStyle(Color.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // Crop beside what it is for: one that can't go, or one with a person in it.
                if let file = desk.files.first(where: { !$0.isSent && ($0.attachment.stop != nil || $0.attachment.hasPerson) }), let whole = file.whole {
                    Button("Crop", systemImage: "crop") { cropping = Cropping(id: file.id, whole: whole) }
                        .font(.footnote)
                        .buttonStyle(.borderless)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("ask-crop")
                }
                if !model.picturesGoToClaude, !desk.files.isEmpty {
                    NavigationLink("Choose Claude or add a key") { BrainSettingsView() }
                        .font(.footnote)
                        .frame(minHeight: 44)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .sheet(item: $cropping) { cropped in
                FoodPhotoCropView(whole: cropped.whole, hint: "Drag the corners so only what should go is left.") { box in
                    Task { await model.cropAskPicture(cropped.id, to: box) }
                }
                .environment(model)
                .talksInFront()
            }
        }
    }

    private var lines: [String] {
        let desk = model.askFiles
        var lines: [String] = []
        if let note = desk.note { lines.append(note) }
        if let stop = desk.files.lazy.compactMap(\.attachment.stopWords).first { lines.append(stop) }
        if desk.files.contains(where: { !$0.isSent && $0.attachment.hasPerson }) { lines.append(AskAttachments.personLine) }
        if !model.picturesGoToClaude, !desk.files.isEmpty { lines.append(AskAttachments.notClaude) }
        if !desk.files.isEmpty, !desk.hasUnsent { lines.append("Goes again with a follow-up.") }
        return lines
    }

    private func item(_ file: AskFilesDesk.File) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Group {
                if let shown = file.shown {
                    Image(decorative: shown.image, scale: 1)
                        .resizable()
                        .scaledToFill()
                        .frame(width: min(side, 96), height: min(side, 96))
                        .clipShape(.rect(cornerRadius: 10))
                        .accessibilityElement()
                        .accessibilityLabel(file.name)
                } else {
                    Label(file.name, systemImage: "doc")
                        .font(.footnote)
                        .lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
                        .frame(maxWidth: 200, minHeight: min(side, 96), alignment: .leading)
                }
            }
            Button {
                model.askFiles.remove(file.id)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(Color.primary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(file.name)")
        }
    }
}

/// Under a high-risk question: what will go, why it asked, and the three answers.
struct EverydayCheckRows: View {
    @Environment(AppModel.self) private var model
    let check: EverydaySendCheck

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(check.reason)
            Text("What will go:")
                .font(.footnote.weight(.semibold))
            Text(check.goes)
                .textSelection(.enabled)
            if let also = check.alsoGoes {
                Text(also)
                    .font(.footnote)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("send-check")
        if !check.earlierTurns.isEmpty || !check.fileWords.isEmpty || !files.isEmpty {
            DisclosureGroup(EverydaySendCheck.showAll) { everything }
                .accessibilityIdentifier("send-check-all")
        }
        Button(EverydaySendCheck.send) { model.answering { await model.sendAfterYes() } }
        Button(EverydaySendCheck.dontSend) { model.dontSend() }
        Button(EverydaySendCheck.change) { model.changeBeforeSending() }
    }

    /// The pictures that would go: each one, or each page of a scan.
    private var files: [CleanPicture] {
        let going = model.askFiles.waiting?.files ?? []
        return model.askFiles.attachments.filter { going.contains($0.id) }.flatMap { file -> [CleanPicture] in
            switch file.content {
            case .picture(let picture): [picture]
            case .scan(let pages): pages
            case .words: []
            }
        }
    }

    /// Every word and picture that goes besides the question, just as it would go.
    private var everything: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !files.isEmpty {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 8) {
                        ForEach(Array(files.enumerated()), id: \.offset) { index, picture in
                            CleanPictureView(picture: picture)
                                .accessibilityLabel(files.count == 1 ? "The picture" : "Picture \(index + 1) of \(files.count)")
                        }
                    }
                }
                .frame(height: 220)
            }
            ForEach(Array(check.fileWords.enumerated()), id: \.offset) { _, words in
                Text(words)
                    .textSelection(.enabled)
            }
            ForEach(Array(check.earlierTurns.enumerated()), id: \.offset) { _, turn in
                VStack(alignment: .leading, spacing: 2) {
                    Text(turn.role == .user ? "You said before" : "Claude said before")
                        .font(.footnote.weight(.semibold))
                    Text(turn.text)
                        .textSelection(.enabled)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A picture opened from the very bytes that would go.
private struct CleanPictureView: View {
    let picture: CleanPicture

    var body: some View {
        if let source = CGImageSourceCreateWithData(picture.bytes as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            Image(decorative: image, scale: 1)
                .resizable()
                .scaledToFit()
                .clipShape(.rect(cornerRadius: 10))
                .accessibilityElement()
        }
    }
}

/// A picture or a PDF dragged onto the box. Words dragged there go into the field as always.
struct AskDrop: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.onDrop(of: [.image, .pdf], isTargeted: nil) { providers in
            guard model.mayAddAskFile() else {
                if !model.vault.policy.allows(.read, on: .askPictures) { model.askFiles.note = "Switch on Pictures you ask about first: tap the plus button." }
                return true
            }
            for provider in providers {
                let isPDF = provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier)
                let name = provider.suggestedName ?? (isPDF ? "PDF" : "Picture")
                _ = provider.loadDataRepresentation(for: isPDF ? UTType.pdf : UTType.image) { data, _ in
                    guard let data else { return }
                    Task { @MainActor in
                        if isPDF {
                            await model.addAskFile(data, name: name)
                        } else {
                            await model.addAskPicture(data)
                        }
                    }
                }
            }
            return true
        }
    }
}
