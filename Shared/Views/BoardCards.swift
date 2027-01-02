import SwiftUI

// The headings and cards of a page Inglenook lays out itself: the Board as a screen, and a week in the conversation.

/// A heading on the page with what belongs to it underneath, as a grouped list's section has.
struct BoardSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.title2.bold())
                .foregroundStyle(Color.primary)
                .accessibilityAddTraits(.isHeader)
            content
        }
    }
}

extension View {
    /// A card Inglenook draws: the grouped list's row colour, no border and no shadow.
    func boardCard() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Surface.card, in: RoundedRectangle(cornerRadius: 16))
    }
}
