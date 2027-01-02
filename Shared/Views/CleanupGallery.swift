import InglenookCore
import SwiftUI

/// What Clean up opens: a group of photos to swipe through, starting at one of them.
struct CleanupGalleryRequest: Identifiable {
    let id = UUID()
    let title: String
    let photos: [PhotoFacts]
    /// True for a burst or near-duplicates, where at least one photo stays.
    let isSet: Bool
    let start: String
}

/// The badge in a photo's corner, as in Photos' Select mode: an empty circle, a tick when the photo
/// is selected to move, or a heart or lock on a favourite or hidden photo, which always stays.
struct PhotoBadge: View {
    let photo: PhotoFacts
    let selected: Bool
    var font: Font = .title3

    var body: some View {
        Group {
            if !PhotoSetChoice.canGo(photo) {
                Image(systemName: photo.isFavourite ? "heart.circle.fill" : "lock.circle.fill")
                    .foregroundStyle(.white, Color.secondary)
            } else if selected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.white, Color.accentColor)
            } else {
                Image(systemName: "circle")
                    .foregroundStyle(.white, .white)
            }
        }
        .symbolRenderingMode(.palette)
        .font(font)
        .shadow(color: .black.opacity(0.35), radius: 1.5)
    }
}

// One way to select, on Clean up, Find and Tidy: a header with Select all, a tick on each thing,
// and the action that removes them in a bar at the bottom.

/// "Select all", or "Deselect all" once everything offered is selected.
struct SelectAllButton: View {
    let ids: [String]
    @Binding var chosen: Set<String>

    var body: some View {
        let all = !ids.isEmpty && Set(ids).isSubset(of: chosen)
        Button {
            if all { chosen.subtract(ids) } else { chosen.formUnion(ids) }
        } label: {
            Text(all ? "Deselect all" : "Select all").tapHeight()
        }
        .buttonStyle(.borderless)
    }
}

/// A section's title with Select all beside it, as in Photos. At the largest text sizes the
/// button goes under the title, so neither breaks mid-word.
struct SelectionHeader: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    let ids: [String]
    @Binding var chosen: Set<String>

    var body: some View {
        let large = typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                           : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        layout {
            Text(title).foregroundStyle(Brand.inkMuted)
            if !large { Spacer(minLength: 8) }
            if !ids.isEmpty {
                SelectAllButton(ids: ids, chosen: $chosen)
                    .font(.subheadline)
                    .textCase(nil)
            }
        }
    }
}

/// The tick in a photo's corner where every photo may be selected.
struct SelectionBadge: View {
    let selected: Bool
    var font: Font = .title3

    var body: some View {
        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, selected ? Color.accentColor : .white)
            .font(font)
            .shadow(color: .black.opacity(0.35), radius: 1.5)
    }
}

/// The bar at the bottom of a screen where things are selected: what the last action did, then
/// the action itself, always in reach, as in Photos. Each button still asks before it acts.
struct SelectionActionBar<Actions: View>: View {
    var result: String?
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 6) {
            if let result {
                Text(result).font(.footnote).multilineTextAlignment(.center)
            }
            actions
        }
        .buttonStyle(.tile)
        .controlSize(.large)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        // The page's own colour: through glass its words sat on whatever had scrolled under them.
        .background(Brand.page)
        .overlay(alignment: .top) { Divider() }
    }
}

/// One square in a Clean up grid: the photo, with its badge. Tapping the badge selects it; tapping
/// the photo opens it larger. Selected photos are dimmed a little, as in Photos.
struct PhotoGridCell: View {
    let photo: PhotoFacts
    let selected: Bool
    let canTick: Bool
    let tick: () -> Void
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay { PhotoThumbnail(id: photo.id, side: 120, showsPreview: !photo.isHidden) }
                .overlay { if selected { Color.white.opacity(0.3) } }
                .clipped()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(PhotoTileStrip.lookLabel(photo.created))
        .overlay(alignment: .bottomTrailing) {
            Button(action: tick) {
                PhotoBadge(photo: photo, selected: selected)
                    .padding(4)
                    .frame(minWidth: 44, minHeight: 44, alignment: .bottomTrailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canTick)
            .accessibilityLabel(PhotoGridCell.badgeLabel(photo))
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }

    static func badgeLabel(_ photo: PhotoFacts) -> String {
        if photo.isFavourite { return "Favourite, always kept" }
        if photo.isHidden { return "Hidden, always kept" }
        return "Select" + (photo.created.map { " photo from " + $0.formatted(Date.FormatStyle(date: .abbreviated).hour().minute()) } ?? "")
    }
}

/// Photos from Clean up, one at a time and as large as the screen allows, swiped through as in
/// Photos, with the same badge in the corner. A strip along the bottom shows the whole group.
/// Read from this device only. Nothing moves until the Move button back on Clean up.
struct CleanupGallery: View {
    @Environment(\.dismiss) private var dismiss
    let request: CleanupGalleryRequest
    @Binding var chosen: Set<String>
    /// The photo on screen, kept by Clean up's session so a lock doesn't lose it. Set to the photo
    /// that was tapped before the gallery opens, so the pager opens on it.
    @Binding var current: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                pager
                filmstrip
            }
            .navigationTitle(request.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(.close)
            .toolbar {
                ToolbarItem(placement: .status) {
                    Text(PhotoSetChoice.selectedLabel(chosen, of: request.photos))
                        .font(.footnote)
                        .foregroundStyle(Color.primary)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 640, minHeight: 560)
        #endif
    }

    /// One photo to a page, in a scroll view that pages: it always comes to rest on a whole photo, on
    /// iPhone, iPad and a Mac's trackpad alike. `current` follows the page on screen, and setting it
    /// (the filmstrip, the arrow keys) scrolls to that photo.
    private var pager: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(request.photos) { photo in
                        page(photo)
                            .containerRelativeFrame([.horizontal, .vertical])
                            .id(photo.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $current)
            .scrollIndicators(.hidden)
            // A lazy row may not have reached the tapped photo when the position is first read, so
            // ask for it once more as the pager appears. No animation: it opens on that photo.
            .onAppear { reader.scrollTo(request.start, anchor: .center) }
            #if os(macOS)
            .focusable()
            .onKeyPress(.leftArrow) { step(-1); return .handled }
            .onKeyPress(.rightArrow) { step(1); return .handled }
            #endif
        }
    }

    private func page(_ photo: PhotoFacts) -> some View {
        PhotoThumbnail(id: photo.id, side: 2048, fill: false, maxHeight: .infinity, showsPreview: !photo.isHidden)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottomTrailing) {
                Button { tick(photo) } label: {
                    PhotoBadge(photo: photo, selected: chosen.contains(photo.id), font: .largeTitle)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canTick(photo))
                .accessibilityLabel(PhotoGridCell.badgeLabel(photo))
                .accessibilityAddTraits(chosen.contains(photo.id) ? .isSelected : [])
                .padding(16)
            }
            .padding(.horizontal, 8)
    }

    #if os(macOS)
    private func step(_ by: Int) {
        guard let index = request.photos.firstIndex(where: { $0.id == current }) else { return }
        withAnimation { current = request.photos[min(max(index + by, 0), request.photos.count - 1)].id }
    }
    #endif

    private var filmstrip: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 3) {
                    ForEach(request.photos) { photo in
                        Button {
                            withAnimation { current = photo.id }
                        } label: {
                            PhotoThumbnail(id: photo.id, side: 52, showsPreview: !photo.isHidden)
                                .overlay { if chosen.contains(photo.id) { Color.white.opacity(0.3) } }
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 4)
                                        .strokeBorder(Color.accentColor, lineWidth: current == photo.id ? 3 : 0)
                                }
                                .overlay(alignment: .bottomTrailing) {
                                    if chosen.contains(photo.id) {
                                        PhotoBadge(photo: photo, selected: true, font: .caption).padding(2)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .id(photo.id)
                        .accessibilityLabel(PhotoTileStrip.lookLabel(photo.created))
                        .accessibilityAddTraits(chosen.contains(photo.id) ? .isSelected : [])
                    }
                }
                .scrollTargetLayout()
            }
            // Comes to rest on a whole thumbnail, never half of one.
            .scrollTargetBehavior(.viewAligned)
            .contentMargins(.horizontal, 12, for: .scrollContent)
            .scrollIndicators(.hidden)
            .frame(height: 60)
            .padding(.vertical, 8)
            .onChange(of: current) { _, id in
                guard let id else { return }
                withAnimation { reader.scrollTo(id, anchor: .center) }
            }
        }
    }

    private func canTick(_ photo: PhotoFacts) -> Bool {
        request.isSet ? PhotoSetChoice.canTick(photo, in: chosen, set: request.photos) : PhotoSetChoice.canGo(photo)
    }

    private func tick(_ photo: PhotoFacts) {
        if request.isSet {
            chosen = PhotoSetChoice.toggled(photo, in: chosen, set: request.photos)
        } else if chosen.contains(photo.id) {
            chosen.remove(photo.id)
        } else if PhotoSetChoice.canGo(photo) {
            chosen.insert(photo.id)
        }
    }
}
