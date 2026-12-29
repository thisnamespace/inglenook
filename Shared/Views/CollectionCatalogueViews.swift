import InglenookCore
import SwiftUI

// A catalogue the user chose, read on this device: how far it has got, then everything it found on one
// screen with one button for all of it. It is somebody else's words, so nothing is added before that tap.

struct CatalogueSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let file: CatalogueReader.File
    let collectionID: ItemCollection.ID
    /// For a list that is there already: only its missing pictures.
    let picturesOnly: Bool
    /// What was added, in words, and the collection as it was before, for Undo.
    let added: (String, ItemCollection) -> Void
    @State private var step: CatalogueReader.Step?
    @State private var found: CatalogueReader.Found?
    @State private var plan: CataloguePlan?
    @State private var problem: String?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let problem { NoticeRow(problem, kind: .problem) }
                    if let plan, let found {
                        summary(plan, found)
                        // At the largest text the button is before the list, not over it.
                        if typeSize.isAccessibilitySize { confirm(plan) }
                        tiles(plan, found)
                    } else if problem == nil {
                        ProgressView(value: step?.progress ?? 0) {
                            Text(step?.words ?? "Opening the catalogue").foregroundStyle(Color.primary)
                        }
                        .accessibilityIdentifier("catalogue-progress")
                        Text("It is read on this device, and nothing is sent. Close this to stop.")
                            .font(.subheadline)
                            .foregroundStyle(Brand.inkMuted)
                    }
                }
                .collectionPage()
            }
            .background(Brand.page.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let plan, !typeSize.isAccessibilitySize { CollectionFootBar { confirm(plan) } }
            }
            .navigationTitle(picturesOnly ? "Pictures" : "From a catalogue")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { CloseToolbarItem() }
        }
        .interactiveDismissDisabled(saving)
        // Closing the sheet cancels it.
        .task { await read() }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 520)
        #endif
    }

    private func summary(_ plan: CataloguePlan, _ found: CatalogueReader.Found) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(plan.isEmpty ? "Nothing new in it" : "Check these against the catalogue").font(.headline).foregroundStyle(Color.primary)
                .accessibilityAddTraits(.isHeader)
            if plan.isEmpty {
                Text(picturesOnly ? "No picture was clearly of one thing on your list." : "Everything in it is on your list already.")
                    .foregroundStyle(Brand.inkMuted)
            } else if !plan.pictured.isEmpty {
                Text("Each picture was matched by the maker's number beside it. Your own photos stay as they are.")
                    .foregroundStyle(Brand.inkMuted)
            }
            if let left = plan.leftWords { Text(left).foregroundStyle(Brand.inkMuted) }
            if let note = found.note { Text(note).foregroundStyle(Brand.inkMuted) }
        }
        .font(.subheadline)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func confirm(_ plan: CataloguePlan) -> some View {
        Button {
            if plan.isEmpty { dismiss() } else { Task { await add(plan) } }
        } label: {
            Text(saving ? "Adding" : plan.isEmpty ? "Done" : plan.confirmWords).frame(maxWidth: .infinity)
        }
        .buttonStyle(CollectionFootButtonStyle(prominent: true))
        .disabled(saving)
        .accessibilityIdentifier("catalogue-confirm")
    }

    private func tiles(_ plan: CataloguePlan, _ found: CatalogueReader.Found) -> some View {
        LazyVGrid(columns: typeSize.isAccessibilitySize ? [GridItem(.adaptive(minimum: 220), spacing: 10, alignment: .top)] : [GridItem(.adaptive(minimum: 104, maximum: 180), spacing: 10, alignment: .top)],
                  alignment: .leading, spacing: 16) {
            ForEach(plan.shown) { item in
                VStack(alignment: .leading, spacing: 4) {
                    CutPicture(jpeg: plan.pictured[item.id].flatMap { found.pictures[$0] }, standIn: item.standIn)
                    Text(item.name).font(.footnote.weight(.semibold)).foregroundStyle(Color.primary)
                    Text([item.code?.value, item.pricePence.map(GiftPrice.text)].compactMap { $0 }.joined(separator: ", "))
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Brand.inkMuted)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel([item.name, item.code?.value, item.pricePence.map(GiftPrice.text),
                                     plan.pictured[item.id] == nil ? "no picture" : "with a picture"].compactMap { $0 }.joined(separator: ", "))
            }
        }
    }

    private func read() async {
        guard found == nil, problem == nil, let collection = model.vault.collections.collections.first(where: { $0.id == collectionID }) else { return }
        do {
            let read = try await CatalogueReader().read(file, for: collection, picturesOnly: picturesOnly) { step = $0 }
            try Task.checkCancellation()
            plan = CataloguePlan(read.entries, pictured: Set(read.pictures.keys), to: collection, from: read.name, picturesOnly: picturesOnly)
            found = read
        } catch is CancellationError {
            // Closed before it was done: nothing was kept.
        } catch {
            problem = error.localizedDescription
        }
    }

    private func add(_ plan: CataloguePlan) async {
        saving = true
        defer { saving = false }
        problem = nil
        do {
            let pictures = plan.pictured.compactMapValues { found?.pictures[$0] }
            guard let before = try await model.addPictures(pictures, from: .catalogue, to: collectionID, with: { $0.add(plan) }) else { return dismiss() }
            added(plan.doneWords, before)
            dismiss()
        } catch {
            problem = "The pictures couldn't be saved, so nothing was added. \(error.localizedDescription)"
        }
    }
}

/// A picture cut out and not yet kept, as a square like the rest, or what stands in for one.
struct CutPicture: View {
    let jpeg: Data?
    let standIn: String
    var corner: CGFloat = 14
    @State private var image: CGImage?

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                } else {
                    ZStack {
                        Brand.tileWash
                        Text(standIn)
                            .font(.title3.weight(.semibold).monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.4)
                            .foregroundStyle(Brand.tileInk)
                            .padding(8)
                    }
                }
            }
            .background(Surface.card)
            .clipShape(.rect(cornerRadius: corner))
            .task(id: jpeg) { image = jpeg.flatMap { PictureSizing.image(from: $0, longestSide: 360) } }
            .accessibilityHidden(true)
    }
}

#if DEBUG
/// Files a UI test hands over as it launches, since it can't work the system's file or photo picker. Read
/// once each, only in a debug build and in the throwaway vault a test runs with (rule 7).
@MainActor enum CollectionTestFiles {
    private static var used: Set<String> = []

    static func catalogue(_ model: AppModel) -> CatalogueReader.File? {
        file("InglenookUITestCatalogue", model).map { CatalogueReader.File.data($0, name: "test.pdf") }
    }

    static func shelf(_ model: AppModel) -> Data? { file("InglenookUITestShelf", model) }

    private static func file(_ name: String, _ model: AppModel) -> Data? {
        guard model.isUITest, let text = ProcessInfo.processInfo.environment[name], used.insert(name).inserted else { return nil }
        return Data(base64Encoded: text)
    }
}
#endif
