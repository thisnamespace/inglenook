import InglenookCore
import SwiftUI

// Looking pictures up by barcode at Open Products Facts (Michael, 29 Dec 2026): Find a picture on a thing's
// page, and Find missing pictures on a collection. One look-up for each tap, as they ask, and none without one.

/// On a thing's page, under Picture: where a looked-up picture is from, or the way to look one up.
struct FindPictureRows: View {
    @Environment(AppModel.self) private var model
    let item: CollectionItem
    let collectionID: ItemCollection.ID
    /// Puts their name for it on the thing. Only from the tap on Use this name.
    let useName: (String) -> Void
    @State private var looking = false
    @State private var found: AppModel.PictureFind?

    var body: some View {
        if let picture = item.picture {
            if picture.from == .openProductsFacts { PictureCredit(picture: picture) }
        } else if !model.pictureLookUpOn {
            SourceSettingsLink(id: .productPictures) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Find a picture by barcode")
                    Text("Off. Switch on Product pictures to use it.").font(.footnote).foregroundStyle(Brand.inkMuted)
                }
            }
        } else if item.pictureCode != nil {
            Button(looking ? "Looking for a picture" : "Find a picture", systemImage: "magnifyingglass") { look() }
                .disabled(looking)
                .accessibilityHint("Sends only its barcode to \(PictureLookUp.name)")
                .accessibilityIdentifier("collection-item-find-picture")
        } else {
            NoticeRow("To look a picture up, put the barcode from its box in Code.")
        }
        if let found {
            // A picture that came is there to see: its credit says the rest.
            if found.added == nil, item.picture == nil { NoticeRow(found.note, kind: found.isProblem ? .problem : .note) }
            if let title = found.title, title != item.name {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(PictureLookUp.name) calls it \u{201C}\(title)\u{201D}.").fixedSize(horizontal: false, vertical: true)
                    Button("Use this name") {
                        useName(title)
                        self.found?.title = nil
                    }
                }
            }
        }
    }

    private func look() {
        guard !looking else { return }
        looking = true
        found = nil
        Task {
            found = await model.findPicture(for: item.id, in: collectionID)
            looking = false
        }
    }
}

/// Where a looked-up picture is from and when, with its licence and a link to its page, as they ask.
struct PictureCredit: View {
    let picture: ItemPicture

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("From \(PictureLookUp.name), \(PictureLookUp.licence). Looked up on \(PriceCheck.dayText(picture.added)).")
                .font(.footnote)
                .foregroundStyle(Brand.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            if let page = PictureLookUp.page(for: picture) {
                Link("See it there", destination: page)
                    .accessibilityHint("Opens its page at \(PictureLookUp.name) in your browser")
            }
        }
    }
}

/// A picture for each thing that has a barcode and none yet, a tap for each: found or not, the next one comes
/// up by itself. One Undo takes back all it found.
struct FindPicturesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let collectionID: ItemCollection.ID
    /// Looked up or skipped, so not asked about again here.
    @State private var passed: Set<CollectionItem.ID> = []
    /// The pictures this visit found, for the one Undo.
    @State private var added: Set<ItemPicture.ID> = []
    @State private var lookedUp = 0
    @State private var last: CollectionItem.ID?
    @State private var looking = false
    @State private var note: String?
    @State private var isProblem = false

    private var collection: ItemCollection? { model.vault.collections.collections.first { $0.id == collectionID } }

    var body: some View {
        let left = collection?.picturesToFind(skipping: passed) ?? []
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !model.pictureLookUpOn {
                        Text("Inglenook can look up a picture by barcode at \(PictureLookUp.name). It is off until you switch it on, and it sends the barcode and nothing else.")
                            .foregroundStyle(Color.primary)
                        SourceSettingsLink(id: .productPictures) { Text("Open Product pictures") }
                    } else if let item = left.first {
                        asking(item, left.count)
                    } else {
                        EmptyState(title: found == 0 ? "Nothing left to look up" : foundWords, systemImage: "checkmark.circle",
                                   message: "Anything else needs a photo of yours, or the barcode from its box.")
                    }
                    if let note { NoticeRow(note, kind: isProblem ? .problem : .note) }
                    if let shown = collection?.items.first(where: { $0.id == last }), shown.picture != nil { justFound(shown) }
                    if found > 0 {
                        Button("Undo", systemImage: "arrow.uturn.backward") { undo() }
                            .frame(minHeight: 44)
                            .disabled(looking)
                            .accessibilityHint(found == 1 ? "Takes back the picture just found" : "Takes back the \(found) pictures just found")
                            .accessibilityIdentifier("find-pictures-undo")
                    }
                }
                .collectionPage()
            }
            .background(Brand.page.ignoresSafeArea())
            .navigationTitle("Find pictures")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 420)
        #endif
    }

    /// Those still there: one you have replaced with a photo of your own since isn't counted, or undone.
    private var found: Int { collection?.items.count { $0.picture.map { added.contains($0.id) } ?? false } ?? 0 }
    private var foundWords: String { "\(found) \(found == 1 ? "picture" : "pictures") found" }

    @ViewBuilder private func asking(_ item: CollectionItem, _ left: Int) -> some View {
        Text([left == 1 ? "The last one" : "\(left) to go", lookedUp > 0 ? "\(foundWords) from \(lookedUp) looked up" : nil]
            .compactMap { $0 }.joined(separator: ". "))
            .font(.subheadline).foregroundStyle(Brand.inkMuted)
        VStack(alignment: .leading, spacing: 2) {
            Text(item.name).font(.title2.bold()).foregroundStyle(Color.primary)
            Text("Barcode \(item.pictureCode?.value ?? "")").font(.subheadline.monospacedDigit()).foregroundStyle(Brand.inkMuted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        Button(looking ? "Looking for a picture" : "Find a picture", systemImage: "magnifyingglass") { look(item) }
            .buttonStyle(CollectionFootButtonStyle(prominent: true))
            .disabled(looking)
            .accessibilityHint("Sends only its barcode to \(PictureLookUp.name)")
            .accessibilityIdentifier("find-pictures-look")
        Button("Skip") {
            note = nil
            passed.insert(item.id)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .disabled(looking)
        .accessibilityHint("Shows the next one")
        FooterText("Each tap sends one barcode to \(PictureLookUp.name), and nothing else about it.").font(.footnote)
    }

    private func justFound(_ item: CollectionItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Just found: \(item.name)").font(.headline).foregroundStyle(Color.primary).fixedSize(horizontal: false, vertical: true)
            CollectionSquare(item: item, badges: false).frame(maxWidth: 200)
            if let picture = item.picture, picture.from == .openProductsFacts { PictureCredit(picture: picture) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .homeCard(padding: 14)
    }

    private func look(_ item: CollectionItem) {
        guard !looking else { return }
        looking = true
        note = nil
        Task {
            let result = await model.findPicture(for: item.id, in: collectionID)
            looking = false
            isProblem = result.isProblem
            // A pause, a lost connection or the source off: this one stays, to try again.
            guard !result.isProblem else { return note = result.note }
            lookedUp += 1
            passed.insert(item.id)
            if let picture = result.added {
                added.insert(picture)
                last = item.id
                AccessibilityNotification.Announcement("Found a picture of \(item.name)").post()
            } else {
                last = nil
                note = "\(item.name): \(result.note)"
            }
        }
    }

    private func undo() {
        let count = found
        model.takeBack(added)
        added = []
        last = nil
        isProblem = false
        note = count == 1 ? "Took back the picture found here." : "Took back the \(count) pictures found here."
    }
}
