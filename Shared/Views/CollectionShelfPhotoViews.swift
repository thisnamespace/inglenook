import InglenookCore
import SwiftUI

/// What a photo of a shelf might show and Inglenook isn't sure of: one tap each. The rest was marked already,
/// with one Undo, which takes these back as well.
struct ShelfQuestions: View {
    let finds: [ShelfFinds.Find]
    let cuts: [CollectionItem.ID: Data]
    let owner: String
    let answer: (ShelfFinds.Find, Bool) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(finds.count == 1 ? "Is this on the shelf?" : "Are these on the shelf?")
                .font(.headline)
                .foregroundStyle(Color.primary)
                .accessibilityAddTraits(.isHeader)
            ForEach(finds) { find in
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
                layout {
                    if let cut = cuts[find.id] { CutPicture(jpeg: cut, standIn: "", corner: 10).frame(width: 48) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(find.name).fontWeight(.semibold).foregroundStyle(Color.primary)
                        Text("It says \u{201C}\(find.read)\u{201D}").font(.subheadline).foregroundStyle(Brand.inkMuted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    HStack(spacing: 8) {
                        choice("Yes", find, isThere: true).accessibilityLabel("Yes, \(owner) has \(find.name)")
                        choice("No", find, isThere: false).accessibilityLabel("No, not \(find.name)")
                    }
                }
            }
        }
        .homeCard(padding: 14)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shelf-questions")
    }

    private func choice(_ word: String, _ find: ShelfFinds.Find, isThere: Bool) -> some View {
        Button { answer(find, isThere) } label: {
            Text(word)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isThere ? Brand.onTile : Brand.tileInk)
                .padding(.horizontal, 14)
                .frame(minWidth: 52, minHeight: 44)
                .background(isThere ? AnyShapeStyle(.tint) : AnyShapeStyle(Brand.tileWash), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
