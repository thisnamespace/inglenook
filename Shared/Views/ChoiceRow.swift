import SwiftUI

/// One choice of several: what it is, what it means in a line, and a tick on the one chosen. The others are in the tint,
/// as anything to tap is.
struct ChoiceRow: View {
    let title: String
    let line: String
    var selected = false
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(selected ? AnyShapeStyle(Color.primary) : AnyShapeStyle(.tint))
                    if !line.isEmpty { Text(line).font(.footnote).foregroundStyle(Brand.inkMuted) }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if selected {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// One of a list where any number may be ticked: what it is, a line on it, and whether it is ticked.
struct TickRow: View {
    let title: String
    let line: String
    /// Something more it does, in full ink.
    var also: String?
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Color.primary)
                    Text(line).font(.footnote).foregroundStyle(Brand.inkMuted)
                    if let also { Text(also).font(.footnote).foregroundStyle(Color.primary) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isOn ? Color.accentColor : Brand.inkMuted)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The one prominent button on a page of set-up. Solid, not glass: a label on glass fails the contrast audit.
struct MainButton: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 440)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .foregroundStyle(Brand.onTile)
        .controlSize(.large)
        .frame(maxWidth: .infinity)
    }
}
