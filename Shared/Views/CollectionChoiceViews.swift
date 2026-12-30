import InglenookCore
import PhotosUI
import SwiftUI

// Saying what a rough name means (Michael, 30 Dec 2026): in the review of Fix and Find pictures, with a picture and
// a number for each thing it may be; wherever a name is typed, as "Did you mean ...?"; and the list of what was
// chosen, to delete. Then the things still without a picture, each with its reason and what can be done.

/// One rough name with what it may be: up to three with pictures to tap, both when it is two things run together,
/// anything else in the range, or as it is.
struct CollectionChoiceCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let job: CollectionJob
    let row: CollectionReview.Row
    @State private var searching = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\u{201C}\(row.name)\u{201D}").font(.headline).foregroundStyle(Color.primary)
                Text(row.choiceWords).font(.subheadline).foregroundStyle(Brand.inkMuted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(row.suggestions) { entry in
                Button { model.choose([entry], for: row.id) } label: { RangeEntryLabel(entry: entry, jpeg: job.choicePictures[entry.id]?.jpeg) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Says \(row.name) is this")
                    .accessibilityIdentifier("collection-choice")
            }
            if row.pair.count == 2 {
                Button { model.choose(row.pair, for: row.id) } label: {
                    Label("Both: \(row.pair[0].name) and \(row.pair[1].name)", systemImage: "square.on.square")
                        .foregroundStyle(Color.primary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("collection-choice-both")
            }
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 16))
            layout {
                Button("Something else") { searching = true }
                    .frame(minHeight: 44)
                    .accessibilityHint("Searches the range for \(row.name)")
                    .accessibilityIdentifier("collection-choice-other")
                Button("Leave it as it is") { model.leaveName(of: row.id) }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("collection-choice-leave")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .homeCard(padding: 14)
        .disabled(job.trying != nil || job.stage == .adding)
        .sheet(isPresented: $searching) { RangeSearchSheet(job: job, row: row).talksInFront() }
    }
}

/// A thing in the range as a row to tap: its picture or its number, its name, and its price.
struct RangeEntryLabel: View {
    let entry: RangeEntry
    let jpeg: Data?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let details = [entry.number?.value, entry.price?.amount].compactMap { $0 }.joined(separator: ", ")
        HStack(spacing: 12) {
            CutPicture(jpeg: jpeg, standIn: CollectionItem(name: entry.name, code: entry.number).standIn, corner: 10)
                .frame(width: typeSize.isAccessibilitySize ? 96 : 64)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).fontWeight(.semibold).foregroundStyle(Color.primary)
                if !details.isEmpty { Text(details).font(.subheadline.monospacedDigit()).foregroundStyle(Brand.inkMuted) }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(details.isEmpty ? entry.name : "\(entry.name), \(details)")
    }
}

/// "Something else": the range's own list, searched as it is typed. Nothing is looked up for it.
struct RangeSearchSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let job: CollectionJob
    let row: CollectionReview.Row
    @State private var words = ""

    var body: some View {
        let found = model.rangeEntries(like: words)
        NavigationStack {
            List {
                Section {
                    TextField("Its name or number", text: $words)
                        .plainInput()
                        .accessibilityLabel("Search the range")
                        .accessibilityIdentifier("range-search-words")
                } footer: {
                    FooterText("For \u{201C}\(row.before?.name ?? row.name)\u{201D}. This searches the list Inglenook has already found, so nothing is sent.")
                }
                .lookRows()
                Section {
                    if found.isEmpty { Text(words.isEmpty ? "There is no list of the range to search." : "Nothing in the range is like that.").foregroundStyle(Brand.inkMuted) }
                    ForEach(found) { entry in
                        Button {
                            model.choose([entry], for: row.id)
                            dismiss()
                        } label: { RangeEntryLabel(entry: entry, jpeg: job.choicePictures[entry.id]?.jpeg) }
                            .buttonStyle(.plain)
                    }
                }
                .lookRows()
                if row.choice != .leftAsItIs {
                    Section {
                        Button("Leave it as it is") {
                            model.leaveName(of: row.id)
                            dismiss()
                        }
                    }
                    .lookRows()
                }
            }
            .lookPage()
            .navigationTitle("Which is it?")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { CloseToolbarItem() }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 480)
        #endif
    }
}

// MARK: Still without

/// The things nothing was found for, each with why and what to do: look again, allow the site it is at, or a photo
/// of one's own.
struct CollectionWithoutSection: View {
    @Environment(AppModel.self) private var model
    let job: CollectionJob
    let rows: [CollectionReview.Row]

    var body: some View {
        let isPrices = job.review?.source == .prices
        VStack(alignment: .leading, spacing: 12) {
            Text(isPrices ? "Still without a price" : "Still without a picture").font(.headline).foregroundStyle(Color.primary).accessibilityAddTraits(.isHeader)
            let sites = shared
            if !sites.isEmpty {
                Button("Allow \(Recipients.list(sites)) and look again") { model.lookAgain(for: Set(rows.map(\.id)), allowing: sites) }
                    .buttonStyle(CollectionFootButtonStyle(prominent: false))
                    .accessibilityHint("Each is asked only for a product's page and its picture")
                    .accessibilityIdentifier("collection-allow-sites")
            } else if rows.count > 1 {
                Button("Try again for these \(rows.count)", systemImage: "arrow.clockwise") { model.lookAgain(for: Set(rows.map(\.id))) }
                    .buttonStyle(CollectionFootButtonStyle(prominent: false))
                    .accessibilityIdentifier("collection-try-all")
            }
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    CollectionWithoutRow(row: row, sites: model.sitesToAllow(for: row.id), takesPhoto: !isPrices)
                    if row.id != rows.last?.id { Divider().padding(.leading, 14) }
                }
            }
            .background(Surface.card, in: .rect(cornerRadius: 16))
        }
        .fixedSize(horizontal: false, vertical: true)
        .disabled(job.trying != nil || job.stage == .adding)
    }

    /// The sites that would do for them, the ones most of them need first. No more than two at a tap, each named.
    private var shared: [String] {
        var counts: [String: Int] = [:]
        for row in rows { for site in model.sitesToAllow(for: row.id) { counts[site, default: 0] += 1 } }
        return counts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(2).map(\.key)
    }
}

private struct CollectionWithoutRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let row: CollectionReview.Row
    let sites: [String]
    let takesPhoto: Bool
    @State private var chosen: PhotosPickerItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name).fontWeight(.semibold).foregroundStyle(Color.primary)
                if let why = row.outcome { Text(why.words).font(.subheadline).foregroundStyle(Brand.inkMuted) }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("collection-without")
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 16))
            layout {
                if let site = sites.first {
                    Button("Allow \(site)") { model.lookAgain(for: [row.id], allowing: [site]) }
                        .frame(minHeight: 44)
                        .accessibilityHint("Then looks there for \(row.name)")
                } else {
                    Button("Try again") { model.lookAgain(for: [row.id]) }
                        .frame(minHeight: 44)
                        .accessibilityLabel("Try again for \(row.name)")
                }
                if takesPhoto {
                    PhotosPicker(selection: $chosen, matching: .images) { Text("Use my own photo") }
                        .frame(minHeight: 44)
                        .accessibilityLabel("Use my own photo for \(row.name)")
                }
            }
            .font(.subheadline.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .onChange(of: chosen) { _, picked in
            guard let picked else { return }
            chosen = nil
            Task {
                // Nothing read is said by the same note as a picture that can't be.
                await model.useOwnPhoto((try? await picked.loadTransferable(type: Data.self)) ?? Data(), for: row.id)
            }
        }
    }
}

// MARK: Where a name is typed

/// "Did you mean ...?" under a name that isn't on the list, with the nearest things that are, and the way to go on
/// with it as it was typed.
struct DidYouMean: View {
    let items: [CollectionItem]
    /// Nil where there is nothing to go on with, as in "Has she got it?".
    var asTyped: String?
    let choose: (CollectionItem) -> Void
    var keep: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Did you mean").font(.headline).foregroundStyle(Color.primary).accessibilityAddTraits(.isHeader)
            ForEach(items) { item in
                Button { choose(item) } label: { CollectionItemRow(item: item, detail: item.code?.value ?? "") }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("did-you-mean")
            }
            if let asTyped {
                Button("No, add \u{201C}\(asTyped)\u{201D}", action: keep)
                    // Its own tap in a form's row, and not the whole row's.
                    .buttonStyle(.borderless)
                    .frame(minHeight: 44)
                    .multilineTextAlignment(.leading)
                    .accessibilityIdentifier("did-you-mean-as-typed")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The same for the name on a box nobody knows, as a sheet of its own.
struct BoxNameSheet: View {
    @Environment(\.dismiss) private var dismiss
    let name: String
    let items: [CollectionItem]
    /// The one it is, or nil to add it as it was typed.
    let choose: (CollectionItem?) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                DidYouMean(items: items, asTyped: name, choose: { item in
                    choose(item)
                    dismiss()
                }, keep: {
                    choose(nil)
                    dismiss()
                })
                .collectionPage()
            }
            .background(Brand.page.ignoresSafeArea())
            .navigationTitle("Which is it?")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { CloseToolbarItem() }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 360)
        #endif
    }
}

// MARK: What was chosen before

/// What rough names were said to mean, so they aren't asked about again: each to swipe away.
struct HeardNamesView: View {
    @Environment(AppModel.self) private var model
    let collectionID: ItemCollection.ID

    var body: some View {
        let names = model.vault.collections.collections.first { $0.id == collectionID }?.heardNames ?? []
        NavigationStack {
            List {
                Section {
                    if names.isEmpty { Text("None yet. When you say what a name means, it is listed here.").foregroundStyle(Brand.inkMuted) }
                    ForEach(names, id: \.name.id) { one in
                        ValueRow("\u{201C}\(one.name.said)\u{201D}", value: one.name.said == one.item.name ? "Left as it is" : one.item.name)
                    }
                    .onDelete { places in forget(places.map { names[$0].name.id }) }
                } footer: {
                    FooterText("Swipe to delete one, and you're asked again next time. They go with the thing, or with the collection, and are never shared.")
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle("Names you've chosen")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { CloseToolbarItem() }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 360)
        #endif
    }

    private func forget(_ ids: [HeardName.ID]) {
        model.update { vault in
            guard var changed = vault.collections.collections.first(where: { $0.id == collectionID }) else { return }
            ids.forEach { changed.forget($0) }
            vault.collections.update(changed)
        }
    }
}
