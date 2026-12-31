import SwiftUI

/// What came of a change that was confirmed: what was done, or why it wasn't.
struct ChangeOutcome: Equatable {
    let words: String
    let refused: Bool

    init(_ words: String, refused: Bool) {
        self.words = words
        self.refused = refused
    }
}

extension NoticeRow {
    /// Where the change's card was. A tick is only for one that was made.
    init(_ outcome: ChangeOutcome) { self.init(outcome.words, kind: outcome.refused ? .problem : .done) }
}
