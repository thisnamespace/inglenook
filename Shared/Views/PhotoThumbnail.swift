import InglenookCore
import SwiftUI

/// A small preview read from this device when it comes on screen, and dropped when it leaves. Photos
/// only in iCloud show an icon instead, and so does a hidden photo, which is never read.
/// VoiceOver skips it: the words beside it say what the photo is and what happens to it.
struct PhotoThumbnail: View {
    @Environment(AppModel.self) private var model
    let id: String
    let side: CGFloat
    var fill = true
    /// The tallest a whole photo (`fill` off) may be drawn.
    var maxHeight: CGFloat = 360
    /// False for a hidden photo: an icon stands in its place.
    var showsPreview = true
    @State private var image: CGImage?
    @State private var loaded = false

    var body: some View {
        Group {
            if let image {
                if fill {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                        .frame(width: side, height: side).clipped()
                } else {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                        .frame(maxHeight: maxHeight)
                }
            } else {
                Image(systemName: placeholder)
                    .foregroundStyle(.secondary)
                    .frame(width: fill ? side : nil, height: fill ? side : 120)
            }
        }
        .accessibilityHidden(true)
        .task(id: id) {
            guard showsPreview else { return }
            image = await model.photos.image(id, side: fill ? side * 2 : side)
            loaded = true
        }
    }

    private var placeholder: String {
        if !showsPreview { return "eye.slash" }
        return loaded ? "icloud" : "photo"
    }
}

/// A row of small previews, scrolled sideways: the photos a burst keeps, the ones that can go, or the
/// photos a card asks to move. Each preview is read as it comes on screen, so a long row reads only
/// what is looked at. With `onLook`, tapping a preview asks for a larger look at that photo.
struct PhotoTileStrip: View {
    let tiles: [PhotoTile]
    var side: CGFloat = 64
    var onLook: ((PhotoTile) -> Void)?

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 6) {
                ForEach(tiles) { tile in
                    // A hidden photo can't be looked at, so its square is not a button.
                    if let onLook, tile.showsPreview {
                        Button {
                            onLook(tile)
                        } label: {
                            square(tile)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Self.lookLabel(tile.created))
                    } else {
                        square(tile)
                    }
                }
            }
            .scrollTargetLayout()
        }
        // Comes to rest on a whole preview, never half of one.
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .frame(height: side)
        // With nothing to tap, VoiceOver skips the row: the words beside it say what it holds.
        .accessibilityHidden(onLook == nil)
    }

    private func square(_ tile: PhotoTile) -> some View {
        PhotoThumbnail(id: tile.id, side: side, showsPreview: tile.showsPreview)
            .background(Color.secondary.opacity(0.15))
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    /// What VoiceOver says for a preview that opens a larger look.
    static func lookLabel(_ created: Date?) -> String {
        "Look at photo" + (created.map { " from " + $0.formatted(Date.FormatStyle(date: .abbreviated).hour().minute()) } ?? "")
    }
}
