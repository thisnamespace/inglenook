import ImageIO
import InglenookCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// Pictures and files by the box: the + menu's ways to add one, what is waiting shown small above the words with a cross,
// the screen that says where they go the first time, what was found in a picture before it goes (`PictureRule`), and the
// card under a question that waits for a yes (`AppModel+AskFiles.swift`).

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
                // A file is a page of writing, so a child's device takes none.
                if wanted == .file, model.picturesAreAChilds {
                    model.askFiles.note = PictureRule.noFiles
                    return
                }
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
            #if DEBUG
            .task { await AskPictureSeed.open(in: model) }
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
                    FooterText(model.picturesAreAChilds
                        ? PictureRule.childIntro + " A picture goes to Claude, made by Anthropic, when you send your question. Inglenook never keeps it, and nothing of your family's goes with it."
                        : "A photo, PDF or text file you attach goes to Claude, made by Anthropic, when you send your question. It asks first about a face, a page of writing or a file. Inglenook never keeps it, and nothing of your family's goes with it.")
                }
                .lookRows()
                if model.vault.policy.allows(.read, on: .askPictures) {
                    Section {
                        if model.picturesGoToClaude {
                            Button("Continue", action: carryOn)
                                .accessibilityIdentifier("ask-pictures-continue")
                        } else if model.picturesAreAChilds {
                            Text(PictureRule.needsGrownUp)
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
                if model.picturesAreAChilds {
                    // The only thing to do with one that can't go.
                    if let file = desk.files.first(where: { PictureRule.stopWords($0.attachment, isChild: true) != nil }) {
                        // The room to tap is in the label: round the button, only the words took a tap.
                        Button { desk.remove(file.id) } label: {
                            Text(PictureRule.takeItOut).frame(minHeight: 44).contentShape(Rectangle())
                        }
                            .font(.footnote)
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("ask-take-out")
                    }
                } else if let file = desk.files.first(where: { !$0.isSent && !$0.attachment.found.isEmpty }), let whole = file.whole {
                    // Crop beside what it is for: one that can't go, or one with a person or a page in it.
                    Button { cropping = Cropping(id: file.id, whole: whole) } label: {
                        Label("Crop", systemImage: "crop").frame(minHeight: 44).contentShape(Rectangle())
                    }
                        .font(.footnote)
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("ask-crop")
                }
                if !model.picturesAreAChilds, let file = desk.files.first(where: { !$0.isSent && $0.attachment.covered.contains(.face) && $0.whole != nil }) {
                    // An adult's tap, for this picture only. They are told and asked again before it goes.
                    Button { Task { await model.cropAskPicture(file.id, to: file.crop, showingFaces: true) } } label: {
                        Label("Leave the face showing", systemImage: "face.smiling").frame(minHeight: 44).contentShape(Rectangle())
                    }
                        .font(.footnote)
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("ask-show-face")
                }
                if !model.picturesGoToClaude, !model.picturesAreAChilds, !desk.files.isEmpty {
                    NavigationLink { BrainSettingsView() } label: {
                        Text("Choose Claude or add a key").frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .font(.footnote)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // At the largest text these took the whole box, and Send was under the keyboard (2 Jan 2027).
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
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
        let isChild = model.picturesAreAChilds
        if let stop = desk.files.lazy.compactMap({ PictureRule.stopWords($0.attachment, isChild: isChild) }).first { lines.append(stop) }
        for file in desk.files where !file.isSent {
            if let covered = PictureCovered.words(file.attachment.covered), !lines.contains(covered) { lines.append(covered) }
            guard case .asks(let found) = PictureRule.standing(file.attachment.found, isChild: isChild) else { continue }
            let note = PictureRule.note(found, isPicture: file.attachment.isPicture)
            if !lines.contains(note) { lines.append(note) }
        }
        if !model.picturesGoToClaude, !desk.files.isEmpty { lines.append(model.noClaudeWords) }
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
        EverydayGoes(check: check)
        Button(EverydaySendCheck.send) { model.answering { await model.sendAfterYes() } }
        Button(EverydaySendCheck.dontSend) { model.dontSend() }
        Button(EverydaySendCheck.change) { model.changeBeforeSending() }
    }
}

/// Everything that goes with a question that waits, to open and read.
private struct EverydayGoes: View {
    @Environment(AppModel.self) private var model
    let check: EverydaySendCheck
    /// The pictures are on the screen already.
    var withoutPictures = false

    var body: some View {
        if !check.earlierTurns.isEmpty || !check.fileWords.isEmpty || !files.isEmpty {
            DisclosureGroup(EverydaySendCheck.showAll) { everything }
                .accessibilityIdentifier(withoutPictures ? "picture-check-all" : "send-check-all")
        }
    }

    /// The pictures that would go: each one, or each page of a scan.
    private var files: [CleanPicture] {
        guard !withoutPictures else { return [] }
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

/// What was found in a picture, before anything goes. An adult may leave it, crop it or send it. A child may only take it out.
private struct AskPictureSheets: ViewModifier {
    @Environment(AppModel.self) private var model
    /// False while another screen is in front, so one picture never opens two.
    let isInFront: Bool
    @State private var shown: AskPictureSheet?

    private var wanted: AskPictureSheet? { isInFront ? model.pictureSheet : nil }

    func body(content: Content) -> some View {
        content
            .task(id: wanted) {
                if shown != wanted { shown = nil }
                guard let wanted, shown == nil else { return }
                // Once the picker or the sheet that asks for consent has gone, so that this one isn't refused.
                do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
                shown = wanted
            }
            .sheet(item: Binding(get: { shown }, set: { if $0 == nil { left() } })) { sheet in
                switch sheet {
                case .asks: PictureCheckSheet()
                case .stopped(let id): PictureStoppedSheet(id: id)
                }
            }
    }

    /// Swiped away: an adult's question isn't sent, and a child's picture is taken out. Only what this sheet was about.
    private func left() {
        switch shown {
        case .asks(let turn): if model.askFiles.waiting?.turn == turn { model.dontSend() }
        case .stopped(let id): model.askFiles.remove(id)
        case nil: break
        }
        shown = nil
    }
}

extension View {
    /// Shows what was found in a picture. `isInFront` is false while another screen covers this one.
    func askPictureSheets(when isInFront: Bool) -> some View { modifier(AskPictureSheets(isInFront: isInFront)) }
}

/// An adult's: what was found, the very pictures, and the tap that sends them.
private struct PictureCheckSheet: View {
    @Environment(AppModel.self) private var model
    /// Held, so the words don't go as the sheet does.
    @State private var check: EverydaySendCheck?
    @State private var pictures: [AskFilesDesk.File] = []
    @State private var cropping: AskFilesDesk.File?

    var body: some View {
        NavigationStack {
            List {
                if let check {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(check.reason).font(.headline)
                            Text(PictureRule.consequence(check.pictureFound, several: check.pictures > 1))
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("picture-check")
                    }
                    .lookRows()
                    ForEach(Array(pictures.enumerated()), id: \.element.id) { index, file in
                        Section {
                            if case .picture(let picture) = file.attachment.content {
                                CleanPictureView(picture: picture)
                                    .frame(maxWidth: .infinity, maxHeight: 260)
                                    .accessibilityLabel(pictures.count == 1 ? "The picture" : "Picture \(index + 1) of \(pictures.count)")
                            }
                            if file.whole != nil, !file.attachment.found.isEmpty {
                                Button(pictures.count == 1 ? PictureRule.crop : "Crop picture \(index + 1)") { cropping = file }
                                    .accessibilityIdentifier("picture-check-crop-\(index + 1)")
                            }
                        }
                        .lookRows()
                    }
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Your question").font(.footnote.weight(.semibold))
                            Text(check.goes)
                            if let also = check.alsoGoes { Text(also).font(.footnote) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .combine)
                        EverydayGoes(check: check, withoutPictures: true)
                        Button(EverydaySendCheck.send) { model.answering { await model.sendAfterYes() } }
                            .accessibilityIdentifier("picture-check-send")
                    }
                    .lookRows()
                }
            }
            .lookPage()
            .navigationTitle("Before it goes")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(.answer(EverydaySendCheck.dontSend)) { model.dontSend() }
        }
        .onAppear {
            guard check == nil, let waiting = model.askFiles.waiting else { return }
            check = waiting.check
            pictures = model.askFiles.files.filter { waiting.files.contains($0.id) && $0.attachment.isPicture }
        }
        .sheet(item: $cropping) { file in
            FoodPhotoCropView(whole: file.whole, hint: "Drag the corners so only what should go is left.") { model.cropBeforeSending(file.id, to: $0) }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 520)
        #else
        .presentationDetents([.large])
        #endif
    }
}

/// A child's: why it can't go and what to do instead. Its one button takes the picture out.
private struct PictureStoppedSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let id: UUID
    /// Held, so the words don't go as the sheet does.
    @State private var words = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(words)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("picture-stopped")
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle("Not this one")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(.answer(PictureRule.takeItOut)) { model.askFiles.remove(id) }
        }
        .onAppear {
            guard words.isEmpty, let file = model.askFiles.files.first(where: { $0.id == id }) else { return }
            words = PictureRule.stopWords(file.attachment, isChild: true) ?? ""
        }
        #if os(macOS)
        .frame(minWidth: 400, minHeight: 260)
        #else
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .solidSheet()
        #endif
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
