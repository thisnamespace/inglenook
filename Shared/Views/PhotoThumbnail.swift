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
                        .frame(maxHeight: 360)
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
/// what is looked at.
struct PhotoTileStrip: View {
    let tiles: [PhotoTile]
    var side: CGFloat = 64

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 6) {
                ForEach(tiles) { tile in
                    PhotoThumbnail(id: tile.id, side: side, showsPreview: tile.showsPreview)
                        .background(Color.secondary.opacity(0.15))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }
        }
        .scrollIndicators(.hidden)
        .frame(height: side)
        .accessibilityHidden(true)
    }
}
