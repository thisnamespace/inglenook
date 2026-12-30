import SwiftUI

/// A row that opens a place: its symbol in the app's colour, its name, and a word or two about how it stands. The
/// one look for Family, Settings, You and a person's page (Michael, 30 Dec 2026).
struct PlaceRow: View {
    let title: String
    let value: String?
    let systemImage: String

    init(_ title: String, value: String? = nil, systemImage: String) {
        self.title = title
        self.value = value
        self.systemImage = systemImage
    }

    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 26
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: systemImage)
                .font(.body.weight(.medium))
                .imageScale(.large)
                .foregroundStyle(Brand.tileInk)
                // It stops growing at 44 points, so the words keep the room at the largest sizes.
                .frame(width: min(side, 44))
                .accessibilityHidden(true)
            if typeSize.isAccessibilitySize {
                // No room for the value beside the name: it goes underneath, in one text over two lines, since two
                // stacked texts in a row are reported as clipped by the audit.
                if let value {
                    Text("\(Text(title))\n\(Text(value).foregroundStyle(Brand.inkMuted))")
                        .accessibilityLabel("\(title), \(value)")
                } else {
                    Text(title)
                }
            } else {
                Text(title).foregroundStyle(Color.primary)
                if let value {
                    Spacer(minLength: 16)
                    Text(value)
                        .foregroundStyle(Brand.inkMuted)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
