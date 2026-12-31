import InglenookCore
import SwiftUI

/// Under the switch of a source that asks Claude, while there is no key: what it needs, and the way to add it. The
/// switch is off until then (`Vault.lacksKey`).
struct NeedsClaudeKeyRows: View {
    var body: some View {
        NoticeRow("This needs a Claude key of your own.", kind: .warning)
        NavigationLink("Add your Claude key") { BrainKeyView(kind: .claude) }
    }
}
