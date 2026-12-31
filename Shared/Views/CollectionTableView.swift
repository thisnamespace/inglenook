import InglenookCore
import SwiftUI

/// A collection as a table, for an iPad and a Mac (Michael, 29 Dec 2026): a row for each thing, sorted by a
/// tap on a heading. It is given what the filters and the search left, as the pictures are. An iPhone and the
/// largest text sizes keep the pictures.
struct CollectionTableView<Actions: View>: View {
    let items: [CollectionItem]
    let open: (CollectionItem.ID) -> Void
    /// The same choices as holding down on a picture.
    @ViewBuilder let actions: (CollectionItem) -> Actions
    /// None to start with: the list's own order.
    @State private var order: [CollectionOrder] = []
    @State private var chosen: CollectionItem.ID?

    var body: some View {
        Table(items.map(CollectionTableRow.init).sorted(using: order), selection: $chosen, sortOrder: $order) {
            TableColumn("Picture") { row in
                CollectionSquare(item: row.item, corner: 8, longestSide: 160, badges: false).frame(width: 40, height: 40)
                    // A table gives VoiceOver every cell, so this one says what it is and not the letter drawn in its place.
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(row.item.picture == nil ? "No picture" : "Picture")
            }
            .width(64)
            TableColumn("Name", sortUsing: CollectionOrder(column: .name)) { row in
                Text(row.name).fontWeight(.semibold).foregroundStyle(Color.primary)
            }
            .width(min: 120, ideal: 220)
            TableColumn("Code", sortUsing: CollectionOrder(column: .code)) { row in
                Text(row.code).monospacedDigit().foregroundStyle(Color.primary)
            }
            .width(min: 60, ideal: 90)
            TableColumn("Status", sortUsing: CollectionOrder(column: .status)) { row in
                Text(row.status).foregroundStyle(Color.primary)
            }
            .width(min: 84, ideal: 120)
            TableColumn("How many", sortUsing: CollectionOrder(column: .count)) { row in
                Text("\(row.count)").monospacedDigit().foregroundStyle(Color.primary)
            }
            .width(min: 60, ideal: 90)
            TableColumn("Price", sortUsing: CollectionOrder(column: .price)) { row in
                Text(row.price).monospacedDigit().foregroundStyle(Color.primary)
                    // With what it is, as VoiceOver reads each cell by itself.
                    .accessibilityLabel(row.price.isEmpty ? "" : "Price \(row.price)")
            }
            .width(min: 60, ideal: 80)
            TableColumn("Note", sortUsing: CollectionOrder(column: .note)) { row in
                Text(row.note).foregroundStyle(Color.primary).lineLimit(3)
            }
            .width(min: 80, ideal: 180)
        }
        .scrollContentBackground(.hidden)
        // A tap on an iPad and a double click on a Mac open the thing.
        .contextMenu(forSelectionType: CollectionItem.ID.self) { ids in
            if let item = items.first(where: { ids.contains($0.id) }) { actions(item) }
        } primaryAction: { ids in
            if let id = ids.first { open(id) }
        }
        .accessibilityIdentifier("collection-table")
    }

    /// Whether this device is one the table is for. A large iPhone on its side is as wide, and too short.
    static var isOffered: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom != .phone
        #else
        true
        #endif
    }
}

/// How the table is sorted: a heading, and which way.
struct CollectionOrder: SortComparator {
    let column: CollectionTableRow.Column
    var order: SortOrder = .forward

    func compare(_ lhs: CollectionTableRow, _ rhs: CollectionTableRow) -> ComparisonResult {
        lhs.compare(rhs, by: column, descending: order == .reverse)
    }
}
