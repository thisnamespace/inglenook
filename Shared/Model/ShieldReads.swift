import Foundation
import InglenookCore

/// What Apple's model found in each part it has read since Inglenook was unlocked, so asking twice about the
/// same week takes no longer the second time. In memory only, and cleared at a lock.
final class ShieldReads: @unchecked Sendable {
    private let lock = NSLock()
    private var found: [String: ShieldModelResult] = [:]
    /// Goes up at each lock, so a read that ends after one keeps nothing.
    private var turn = 0

    func look(up text: String) -> (ShieldModelResult?, turn: Int) {
        lock.withLock { (found[text], turn) }
    }

    func keep(_ result: ShieldModelResult, for text: String, turn: Int) {
        lock.withLock {
            guard turn == self.turn else { return }
            if found.count >= 40 { found.removeAll() }
            found[text] = result
        }
    }

    func clear() {
        lock.withLock {
            found.removeAll()
            turn += 1
        }
    }
}
