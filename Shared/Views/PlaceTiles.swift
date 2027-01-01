import InglenookCore
import SwiftUI

// The features as Everyday and Family show them (agreed 1 Jan 2027): a tile each, two across on an iPhone and four on an
// iPad, always in the same order so each stays where it was learned. At the largest text sizes they are rows, so no name
// is cut. A tile's second line is how it stands, and Money, Gift ideas and Health say nothing there: someone may be
// looking over your shoulder.

/// One part of a tab: its name, and a tile for each feature in it that this device has.
struct PlaceGroupSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var widthClass
    let group: PlaceGroup
    let open: (FeaturePlace) -> Void

    private var across: Int { widthClass == .regular ? 4 : 2 }

    var body: some View {
        let places = group.places.filter { $0.isOffered(by: model) }
        if !places.isEmpty {
            Section {
                if typeSize.isAccessibilitySize {
                    ForEach(places) { place in
                        NavigationLink { place.page } label: {
                            PlaceRow(place.title, value: model.standing(of: place), systemImage: place.systemImage)
                        }
                        .accessibilityIdentifier("place-\(place.rawValue)")
                    }
                } else {
                    tiles(places)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } header: {
                SectionHeader(group.title)
            }
            .lookRows()
        }
    }

    private func tiles(_ places: [FeaturePlace]) -> some View {
        let rows = stride(from: 0, to: places.count, by: across).map { Array(places[$0..<min($0 + across, places.count)]) }
        return VStack(spacing: 10) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 10) {
                    // Buttons, not links: several links in one row of a list open one another's pages.
                    ForEach(row) { place in
                        Button { open(place) } label: { PlaceTile(place: place, standing: model.standing(of: place)) }
                            .accessibilityIdentifier("place-\(place.rawValue)")
                    }
                    // A short row's tiles are as wide as the rest.
                    ForEach(row.count..<across, id: \.self) { _ in Color.clear.frame(maxWidth: .infinity).accessibilityHidden(true) }
                }
                // Each as tall as the tallest beside it.
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .buttonStyle(.plain)
    }
}

/// A symbol, a name, and how it stands.
private struct PlaceTile: View {
    let place: FeaturePlace
    let standing: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: place.systemImage)
                .font(.title3.weight(.medium))
                .foregroundStyle(Brand.tileInk)
                .frame(minHeight: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(place.title).fontWeight(.semibold).foregroundStyle(Color.primary)
                if let standing { Text(standing).font(.subheadline).foregroundStyle(Brand.inkMuted) }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Surface.card, in: .rect(cornerRadius: 16))
        .contentShape(.rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

extension AppModel {
    /// How a feature stands, in a word or two, for its tile. Nil where there is nothing to say, or it is private.
    func standing(of place: FeaturePlace) -> String? {
        switch place {
        case .toDo:
            guard remindersOn, !systemRefusesReminders else { return nil }
            let board = toDoBoard(), late = board.items(.overdue).count, today = board.items(.today).count
            return late > 0 ? "\(late + today) due" : today > 0 ? "\(today) today" : nil
        case .shopping:
            let count = aroundTheHouseState.shoppingToBuy
            return count > 0 ? "\(count) to buy" : nil
        case .meals: return aroundTheHouseState.tonight.map { "\($0) tonight" }
        default: return nil
        }
    }

    /// The same for what matters most on Home, which is the person's own page, or what it is for.
    func homeLine(of place: FeaturePlace, now: Date) -> String {
        switch place {
        case .bills:
            return AroundTheHouse(aroundTheHouseState, now: now, calendar: .current).rows.first { $0.feature == .bills }?.value ?? place.line
        case .workouts: return vault.workouts.next.map { "Next: \($0.name)" } ?? place.line
        default: return standing(of: place) ?? place.line
        }
    }
}

/// Your face, in the bar of every tab but Settings, which has the same things on it. It opens You.
private struct YourFace: ViewModifier {
    func body(content: Content) -> some View {
        content.toolbar {
            #if os(iOS)
            ToolbarItem(placement: .topBarTrailing) { HomeFace() }.sharedBackgroundVisibility(.hidden)
            #else
            ToolbarItem(placement: .primaryAction) { HomeFace() }.sharedBackgroundVisibility(.hidden)
            #endif
        }
    }
}

extension View {
    func yourFaceInBar() -> some View { modifier(YourFace()) }
}
