import InglenookCore
import SwiftUI

/// Under a turn about a collection: which one it is about, when that isn't clear, or the way to it. Fix is
/// asked of a brain only from its own sheet, once this button is tapped, as on the collection's page.
struct CollectionTurnRows: View {
    @Environment(AppModel.self) private var model
    let exchange: AppModel.Exchange
    let turn: CollectionTurn
    /// Nothing can be chosen while an answer is on its way, or once the turn has been answered.
    var disabled = false
    @State private var fixing = false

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
            if turn.ask.job == .fix, model.brainAvailable(for: .ask) {
                Button("Fix \(collection.name)", systemImage: "wand.and.sparkles") { fixing = true }
                    .disabled(disabled)
                    .accessibilityIdentifier("conversation-fix-collection")
                    .sheet(isPresented: $fixing) { FixCollectionSheet(collectionID: collection.id).talksInFront() }
            }
            NavigationLink("Open \(collection.name)") { CollectionView(collectionID: collection.id) }
                .accessibilityIdentifier("conversation-open-collection")
        }
    }
}
