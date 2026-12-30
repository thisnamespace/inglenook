import InglenookCore
import SwiftUI

/// Under a turn about a collection: which one it is about, when that isn't clear, or the way to it. Fix and
/// Find pictures start only from their own sheet, once this button is tapped, as on the collection's page.
struct CollectionTurnRows: View {
    @Environment(AppModel.self) private var model
    let exchange: AppModel.Exchange
    let turn: CollectionTurn
    /// Nothing can be chosen while an answer is on its way, or once the turn has been answered.
    var disabled = false
    @State private var working = false
    /// Which job was tapped, kept while its sheet is up: filling an empty one doesn't turn Fix into the other.
    @State private var tappedFix: Bool?

    private var collections: [ItemCollection] {
        model.vault.collections.collections.filter { turn.ask.collections.contains($0.id) }
    }

    var body: some View {
        if collections.count > 1 {
            ForEach(collections) { collection in
                Button(CollectionAsk.title(collection)) { model.choose(collection, for: exchange) }
                    .disabled(disabled)
            }
        } else if let collection = collections.first {
            // An empty one has nothing to picture: Fix fills it in first.
            let fixes = tappedFix ?? (turn.ask.job == .fix || collection.items.isEmpty)
            // Kept while its sheet is up, though the last picture may be in by then.
            if working || (fixes ? model.brainAvailable(for: .ask) : collection.items.contains(where: { $0.picture == nil })) {
                Button(fixes ? "Fix \(collection.name)" : "Find pictures", systemImage: fixes ? "wand.and.sparkles" : "photo.on.rectangle.angled") {
                    tappedFix = fixes
                    working = true
                }
                    .disabled(disabled)
                    .accessibilityIdentifier(fixes ? "conversation-fix-collection" : "conversation-find-pictures")
                    .sheet(isPresented: $working, onDismiss: { tappedFix = nil }) {
                        CollectionJobSheet(kind: fixes ? .fix : .pictures(only: nil), collectionID: collection.id).talksInFront()
                    }
            }
            NavigationLink("Open \(collection.name)") { CollectionView(collectionID: collection.id) }
                .accessibilityIdentifier("conversation-open-collection")
        }
    }
}
