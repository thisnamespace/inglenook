import InglenookCore
import PhotosUI
import SwiftUI

// One thing in a collection, with its picture (Michael, 27 Dec 2026): the tile in the grid and the page it
// opens. Pictures are the family's own photos, cut from a catalogue they chose or found on a product's page, kept
// encrypted on this device and deleted a week after the item.

/// A picture from the sealed files, or its code or first letter while there is none.
struct CollectionPicture: View {
    @Environment(AppModel.self) private var model
    let picture: ItemPicture?
    /// The longer side it is shown at, in pixels, so a grid doesn't hold full-size pictures.
    let longestSide: Int
    /// What to show in place of a picture: `CollectionItem.standIn`.
    var standIn: String?
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if let image {
                // A photo fills its place. A picture cut from a catalogue or found on a product's page is the thing
                // and no more, so it is shown whole.
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: picture?.from.isOnlyTheThing == true ? .fit : .fill)
            } else {
                Brand.tileWash
                if let standIn {
                    Text(standIn)
                        .font(.title3.weight(.semibold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .foregroundStyle(Brand.tileInk)
                        .padding(8)
                } else {
                    Image(systemName: "square.stack.3d.up").font(.title2).foregroundStyle(Brand.tileInk)
                }
            }
        }
        .task(id: picture?.id) {
            image = nil
            if let picture { image = await model.picture(picture, longestSide: longestSide) }
        }
        .accessibilityHidden(true)
    }
}

/// An item's picture as a square, the way every collection screen shows it: whole and ticked when they
/// have it, a heart when it is wanted, and faded behind a dashed edge while it is still to find.
struct CollectionSquare: View {
    let item: CollectionItem
    var corner: CGFloat = 14
    var longestSide = 540
    /// Off for the small square in a list, where the words beside it say it.
    var badges = true

    private var isGap: Bool { item.state == .missing }

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                CollectionPicture(picture: item.picture, longestSide: longestSide, standIn: item.standIn)
                    .saturation(isGap && item.picture != nil ? 0 : 1)
                    .opacity(isGap && item.picture != nil ? 0.45 : 1)
            }
            .background(Surface.card)
            .clipShape(.rect(cornerRadius: corner))
            .overlay {
                if item.state != .have {
                    RoundedRectangle(cornerRadius: corner)
                        .strokeBorder(Brand.inkMuted, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if badges, item.state == .have {
                    badge("checkmark", ink: Brand.onTile, fill: AnyShapeStyle(.tint))
                } else if badges, item.state == .want {
                    badge("heart.fill", ink: Brand.tileInk, fill: AnyShapeStyle(Surface.card))
                }
            }
            .overlay(alignment: .topLeading) {
                if badges, item.spares > 0 {
                    Text("\u{00D7} \(item.spares + 1)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.primary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Surface.card, in: .rect(cornerRadius: 8))
                        .padding(6)
                }
            }
            .accessibilityHidden(true)
    }

    private func badge(_ symbol: String, ink: Color, fill: AnyShapeStyle) -> some View {
        // A fixed size inside its fixed circle: at the largest text the heart grew past the circle
        // and the tile's edge (29 Dec 2026). The state is in words under the square too.
        Image(systemName: symbol)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(ink)
            .frame(width: 24, height: 24)
            .background(fill, in: Circle())
            .overlay { Circle().strokeBorder(Surface.card, lineWidth: 2) }
            .padding(6)
    }
}

/// One thing in the grid: its picture, its name, and its code with what is left to do about it.
struct CollectionTile: View {
    let item: CollectionItem
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CollectionSquare(item: item)
            Text(item.name)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if !detail.isEmpty {
                Text(detail)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Brand.inkMuted)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([item.name, detail, item.state == .have ? item.stateWords : nil].compactMap { $0 }.filter { !$0.isEmpty }
            .joined(separator: ", "))
    }
}

/// The same thing as a row: its picture small, its name, and whether they have it. At the largest text
/// sizes the words have the whole width, one under the other.
struct CollectionItemRow: View {
    let item: CollectionItem
    let detail: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let words = VStack(alignment: .leading, spacing: 2) {
            Text(item.name).fontWeight(.semibold).foregroundStyle(Color.primary)
            if !detail.isEmpty { Text(detail).font(.subheadline.monospacedDigit()).foregroundStyle(Brand.inkMuted) }
        }
        .multilineTextAlignment(.leading)
        let state = Text(item.stateWords)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(item.state == .have ? Brand.tileInk : Color.primary)
        return Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    words
                    state
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 12) {
                    CollectionSquare(item: item, corner: 10, longestSide: 160, badges: false).frame(width: 48)
                    words.frame(maxWidth: .infinity, alignment: .leading)
                    state
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// One thing's page: its picture, whether they have it, its code, how many, and a note.
struct CollectionItemView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let itemID: CollectionItem.ID
    let collectionID: ItemCollection.ID
    @State private var name = ""
    @State private var code = ""
    @State private var note = ""
    @State private var chosen: PhotosPickerItem?
    @State private var working = false
    @State private var problem: String?
    @State private var codeProblem = false
    @State private var confirmingDelete = false
    @State private var taking = false
    @State private var finding = false
    @State private var pricing = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var widthClass

    private var collection: ItemCollection? { model.vault.collections.collections.first { $0.id == collectionID } }
    private var item: CollectionItem? { collection?.items.first { $0.id == itemID } }

    var body: some View {
        if let item, let collection {
            page(item, collection)
        } else {
            Text("This has been deleted.").navigationTitle("Collection")
        }
    }

    private func page(_ item: CollectionItem, _ collection: ItemCollection) -> some View {
        Form {
            Section {
                // Beside each other where there is room: on an iPad the picture alone left half the row empty.
                let layout = widthClass == .compact || typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(alignment: .center, spacing: 24))
                layout {
                    Color.clear
                        .aspectRatio(4 / 3, contentMode: .fit)
                        .overlay {
                            CollectionPicture(picture: item.picture, longestSide: SealedPicture.longestSide, standIn: item.standIn)
                        }
                        .clipShape(.rect(cornerRadius: 16))
                        .frame(maxWidth: 520)
                        .accessibilityElement()
                        .accessibilityLabel(item.picture == nil ? "No picture yet" : "A picture of \(item.name)")
                        .accessibilityAddTraits(.isImage)
                    VStack(alignment: .leading, spacing: 12) {
                        Text([collection.name, item.code?.value].compactMap { $0 }.joined(separator: ", "))
                            .font(.subheadline)
                            .foregroundStyle(Brand.inkMuted)
                        Picker(collection.owner, selection: Binding(get: { item.state }, set: { state in
                            change { $0.state = state; if state == .have { $0.bought = nil } }
                        })) {
                            Text("Has it").tag(CollectionItem.State.have)
                            Text("Wanted").tag(CollectionItem.State.want)
                            Text(typeSize.isAccessibilitySize ? "Still needed" : "Needed").tag(CollectionItem.State.missing)
                        }
                        .modifier(StatePickerStyle(large: typeSize.isAccessibilitySize))
                        .accessibilityIdentifier("collection-item-state")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                .listRowBackground(Color.clear)
            }
            .lookRows()
            Section {
                if item.state == .have {
                    Stepper("How many: \(item.count ?? 1)", value: Binding(get: { item.count ?? 1 }, set: { count in change { $0.count = count > 1 ? count : nil } }), in: 1...999)
                } else {
                    Toggle("I've bought it", isOn: Binding(get: { item.bought != nil }, set: { on in change { $0.bought = on ? BoughtMark(on: Date()) : nil } }))
                }
                // Each says what it is, in words and to VoiceOver: the audit found the code field with no
                // name (29 Dec 2026).
                labelled("Name") { TextField("Name", text: $name, axis: .vertical).onSubmit(saveWords).accessibilityLabel("Name") }
                labelled("Code") { TextField("Such as FS-53", text: $code).plainInput().onSubmit(saveWords).accessibilityLabel("Code") }
                if codeProblem { NoticeRow("A code is up to 12 letters and numbers with at least one number, or a barcode.", kind: .warning) }
                labelled("Note") { TextField("Who it's from, or what's missing", text: $note, axis: .vertical).accessibilityLabel("Note") }
                if let barcode = item.barcode { ValueRow("Barcode", value: barcode.value) }
                if let price = item.pricePence { ValueRow("Price in the catalogue", value: GiftPrice.text(price)) }
            } header: {
                SectionHeader("Details")
            } footer: {
                if item.state != .have { FooterText("Bought is only for you to see. It's never shared with the family.") }
            }
            .lookRows()
            Section {
                ForEach(item.priceWords(), id: \.self) { Text($0).foregroundStyle(Color.primary).fixedSize(horizontal: false, vertical: true) }
                if let page = item.lastPrice?.address {
                    Link("See it there", destination: page)
                        .accessibilityHint("Opens its page at \(item.lastPrice?.site ?? "the shop") in your browser")
                }
                Button(item.lastPrice == nil ? "Look up its price" : "Check the price now", systemImage: "sterlingsign") { pricing = true }
                    .accessibilityIdentifier("collection-item-check-price")
                if item.prices != nil { Button("Remove the prices", role: .destructive) { change { $0.prices = nil } } }
            } header: {
                SectionHeader("Last price seen")
            } footer: {
                FooterText("What a shop asked on the day it was looked up, not what you paid. It only changes when you ask.")
            }
            .lookRows()
            Section {
                if item.picture == nil {
                    Button("Find a picture", systemImage: "photo.badge.magnifyingglass") { finding = true }
                        .accessibilityIdentifier("collection-item-find-picture")
                }
                #if os(iOS)
                if PhotoTaker.canTake {
                    Button("Take a photo", systemImage: "camera") { taking = true }.disabled(working)
                }
                #endif
                PhotosPicker(selection: $chosen, matching: .images) {
                    Label(working ? "Adding the picture" : item.picture == nil ? "Choose a photo" : "Choose another photo", systemImage: "photo.on.rectangle")
                }
                .disabled(working)
                if let picture = item.picture {
                    Text(picture.savedWords()).foregroundStyle(Color.primary).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("collection-item-saved")
                    if picture.from == .openProductsFacts { PictureCredit(picture: picture) }
                    Button("Remove the picture", role: .destructive) { model.removePicture(from: itemID, in: collectionID) }
                }
                if let problem { NoticeRow(problem, kind: .problem) }
            } header: {
                SectionHeader("Picture")
            } footer: {
                FooterText("A small copy is kept encrypted on this device, without where or when a photo was taken. No AI is sent it, it is never shared, and it goes when you delete this.")
            }
            .lookRows()
            Section {
                Button("Delete this", role: .destructive) { confirmingDelete = true }
            }
            .lookRows()
        }
        .lookPage()
        .pushedTitle(item.name)
        .onAppear {
            name = item.name
            code = item.code?.value ?? ""
            note = item.note ?? ""
        }
        .onDisappear(perform: saveWords)
        .onChange(of: chosen) { _, picked in
            guard let picked else { return }
            chosen = nil
            Task {
                guard let data = try? await picked.loadTransferable(type: Data.self) else { return problem = AppModel.PictureProblem.unreadable.errorDescription }
                await add(data)
            }
        }
        .sheet(isPresented: $finding) { CollectionJobSheet(kind: .pictures(only: [itemID]), collectionID: collectionID).talksInFront() }
        .sheet(isPresented: $pricing) { CollectionJobSheet(kind: .prices(only: [itemID]), collectionID: collectionID).talksInFront() }
        #if os(iOS)
        .fullScreenCover(isPresented: $taking) {
            PhotoTaker { data in
                taking = false
                if let data { Task { await add(data) } }
            }
            .ignoresSafeArea()
        }
        #endif
        .confirmationDialog("Delete \(item.name)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                model.update { $0.collections.deleteItem(itemID, from: collectionID) }
                dismiss()
            }
        } message: {
            Text("Its picture goes too. This can't be undone.")
        }
    }

    /// A field with its name before it, since a filled one, such as "4531", doesn't say what it is.
    private func labelled(_ title: String, @ViewBuilder _ field: () -> some View) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return layout {
            Text(title).foregroundStyle(Brand.inkMuted).frame(minWidth: 52, alignment: .leading).accessibilityHidden(true)
            field()
        }
    }

    private func change(_ edit: (inout CollectionItem) -> Void) {
        model.update { $0.collections.change(itemID, in: collectionID, edit) }
    }

    /// What was typed, saved on Return and on leaving. A name can't be emptied, and a code that isn't one is
    /// left as it was.
    private func saveWords() {
        guard let item else { return }
        // One line, and no longer than a name may be.
        let typedName = CollectionItem(name: name).name, typedCode = code.trimmingCharacters(in: .whitespaces)
        let typedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let read = ProductCode(printed: typedCode)
        codeProblem = !typedCode.isEmpty && read == nil
        var next = item
        if !typedName.isEmpty { next.name = typedName }
        if !codeProblem { next.code = read }
        next.note = typedNote.isEmpty ? nil : String(typedNote.prefix(CollectionItem.maxNoteLength))
        guard next != item else { return }
        change { $0 = next }
    }

    private func add(_ photo: Data) async {
        working = true
        problem = nil
        defer { working = false }
        do {
            try await model.setPicture(photo, on: itemID, in: collectionID)
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// Three side by side, or a menu at the largest text sizes, where the words wouldn't fit.
private struct StatePickerStyle: ViewModifier {
    let large: Bool

    func body(content: Content) -> some View {
        if large {
            content.pickerStyle(.menu)
        } else {
            content.pickerStyle(.segmented).labelsHidden()
        }
    }
}

#if os(iOS)
/// The camera, for one photo, handed back and not put in Photos.
struct PhotoTaker: UIViewControllerRepresentable {
    /// Nil when it was cancelled.
    let done: (Data?) -> Void

    @MainActor static var canTake: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ camera: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (Data?) -> Void

        init(done: @escaping (Data?) -> Void) { self.done = done }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            done((info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.9))
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}
#endif
