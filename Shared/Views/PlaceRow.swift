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
                // The symbol stops growing where its room does: a wide one went over the words at the largest sizes.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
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

/// The mark iOS puts on a link, for a button in a list that opens something: a sheet, or a form.
private struct OpensRow: ViewModifier {
    func body(content: Content) -> some View {
        HStack(spacing: 8) {
            content
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Brand.inkMuted)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }
}

#if os(iOS)
/// A row that opens in place, with the same quiet chevron as one that opens a page: iOS drew its own in black beside them.
/// Every Form and List has it through `lookPage()`. The rows inside stay rows of the list.
struct OpensInPlace: DisclosureGroupStyle {
    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation { configuration.isExpanded.toggle() }
        } label: {
            HStack(spacing: 8) {
                configuration.label
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    // As grey as the chevron iOS draws on the rows around it.
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
                    .rotationEffect(.degrees(configuration.isExpanded ? 90 : 0))
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(configuration.isExpanded ? "Open" : "Closed")
        if configuration.isExpanded { configuration.content }
    }
}
#endif

extension View {
    /// Put on a button's label in a list, so words in plain ink show they can be tapped.
    func opensRow() -> some View { modifier(OpensRow()) }
}
