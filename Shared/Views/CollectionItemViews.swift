import InglenookCore
import PhotosUI
import SwiftUI

// One thing in a collection, with its picture (Michael, 27 Dec 2026): the tile in the grid and the page it
// opens. Pictures are the family's own photos, kept encrypted on this device and deleted with the item.

/// A picture from the sealed files, or a quiet stand-in while there is none.
struct CollectionPicture: View {
    @Environment(AppModel.self) private var model
    let picture: ItemPicture?
    /// The longer side it is shown at, in pixels, so a grid doesn't hold full-size pictures.
    let longestSide: Int
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            } else {
                Brand.tileWash
                Image(systemName: "shippingbox").font(.title2).foregroundStyle(Brand.tileInk)
            }
        }
        .task(id: picture?.id) {
            image = nil
            if let picture { image = await model.picture(picture, longestSide: longestSide) }
        }
        .accessibilityHidden(true)
    }
}

struct CollectionTile: View {
    let item: CollectionItem
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay { CollectionPicture(picture: item.picture, longestSide: 540) }
                .clipShape(.rect(cornerRadius: 12))
            Text(item.name)
                .font(.subheadline)
                .foregroundStyle(Color.primary)
                .lineLimit(2)
            if !detail.isEmpty {
                Text(detail).font(.footnote).foregroundStyle(Brand.inkMuted).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Tiles in as many columns as fit, each at least `minimum` wide and at most `maximum`, every row
/// as tall as its tallest tile, so a list row around it is given the height it needs.
struct TileGrid: Layout {
    var minimum: CGFloat
    var maximum: CGFloat
    var spacing: CGFloat
    var rowSpacing: CGFloat

    private func columns(for width: CGFloat) -> (count: Int, width: CGFloat) {
        let count = max(1, Int((width + spacing) / (minimum + spacing)))
        let each = (width - spacing * CGFloat(count - 1)) / CGFloat(count)
        return (count, min(maximum, max(each, 0)))
    }

    private func rowHeights(_ subviews: Subviews, count: Int, width: CGFloat) -> [CGFloat] {
        stride(from: 0, to: subviews.count, by: count).map { start in
            subviews[start..<min(start + count, subviews.count)]
                .map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
                .max() ?? 0
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? (maximum * 2 + spacing)
        let (count, each) = columns(for: width)
        let heights = rowHeights(subviews, count: count, width: each)
        let height = heights.reduce(0, +) + rowSpacing * CGFloat(max(heights.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (count, each) = columns(for: bounds.width)
        let heights = rowHeights(subviews, count: count, width: each)
        var y = bounds.minY
        for (row, height) in heights.enumerated() {
            for column in 0..<count {
                let index = row * count + column
                guard index < subviews.count else { break }
                let x = bounds.minX + CGFloat(column) * (each + spacing)
                subviews[index].place(at: CGPoint(x: x, y: y), anchor: .topLeading,
                                      proposal: ProposedViewSize(width: each, height: height))
            }
            y += height + rowSpacing
        }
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
                if item.picture != nil {
                    Color.clear
                        .aspectRatio(4 / 3, contentMode: .fit)
                        .overlay { CollectionPicture(picture: item.picture, longestSide: SealedPicture.longestSide) }
                        .clipShape(.rect(cornerRadius: 12))
                        .accessibilityElement()
                        .accessibilityLabel("A picture of \(item.name)")
                        .accessibilityAddTraits(.isImage)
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
                if item.picture != nil {
                    Button("Remove the picture", role: .destructive) { model.removePicture(from: itemID, in: collectionID) }
                }
                if let problem { NoticeRow(problem, kind: .problem) }
            } footer: {
                FooterText("A small copy is kept encrypted on this device, without where or when it was taken. No AI is sent it, and it goes when you delete this.")
            }
            .lookRows()
            Section {
                Picker("\(collection.owner)", selection: Binding(get: { item.state }, set: { state in
                    change { $0.state = state; if state == .have { $0.bought = nil } }
                })) {
                    Text("Has it").tag(CollectionItem.State.have)
                    Text("Wants it").tag(CollectionItem.State.want)
                    Text("Still needs it").tag(CollectionItem.State.missing)
                }
                if item.state == .have {
                    Stepper("How many: \(item.count ?? 1)", value: Binding(get: { item.count ?? 1 }, set: { count in change { $0.count = count > 1 ? count : nil } }), in: 1...999)
                } else {
                    Toggle("I've bought it", isOn: Binding(get: { item.bought != nil }, set: { on in change { $0.bought = on ? BoughtMark(on: Date()) : nil } }))
                }
            } footer: {
                if item.state != .have { FooterText("Bought is only for you to see. It's never shared with the family.") }
            }
            .lookRows()
            Section {
                TextField("Name", text: $name, axis: .vertical).onSubmit(saveWords)
                TextField("Code, such as FS-53", text: $code).plainInput().onSubmit(saveWords)
                if codeProblem { NoticeRow("A code is up to 12 letters and numbers with at least one number, or a barcode.", kind: .warning) }
                TextField("A note", text: $note, axis: .vertical)
                if let barcode = item.barcode { ValueRow("Barcode", value: barcode.value) }
                if let price = item.pricePence { ValueRow("Price in the catalogue", value: GiftPrice.text(price)) }
            } header: {
                SectionHeader("Details")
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
                model.dropUnusedPictures()
                dismiss()
            }
        } message: {
            Text("Its picture goes too. This can't be undone.")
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

#if os(iOS)
/// The camera, for one photo, handed back and not put in Photos.
private struct PhotoTaker: UIViewControllerRepresentable {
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
