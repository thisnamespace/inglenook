import Foundation

/// Runs a save once for a burst of changes, rather than once for each.
///
/// The vault is sealed and written whole, so a text field that saves on every keystroke wrote the
/// whole vault for every letter. The first change starts the delay; changes within it ride along,
/// and the save runs once at its end with whatever is current then. The delay starts with the
/// first change, not the last, so steady typing still saves at least once a second.
///
/// Anything that must be on disk now, such as locking or going to the background, calls `cancel()`
/// and saves itself, or calls `flush()`.
@MainActor
public final class CoalescedSave {
    public let delay: Duration
    private var pending: Task<Void, Never>?
    private var action: (@MainActor () -> Void)?

    nonisolated public init(delay: Duration = .seconds(1)) {
        self.delay = delay
    }

    /// True while a save is waiting for its delay to end.
    public var isPending: Bool { pending != nil }

    /// Asks for a save. Runs `action` once the delay is over, with only the latest action of the
    /// burst; calling it again before then doesn't push the save back.
    public func schedule(_ action: @escaping @MainActor () -> Void) {
        self.action = action
        guard pending == nil else { return }
        let delay = delay
        pending = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.run()
        }
    }

    /// Runs a waiting save now. Does nothing when none waits.
    public func flush() {
        pending?.cancel()
        run()
    }

    /// Drops a waiting save, for a caller about to save itself.
    public func cancel() {
        pending?.cancel()
        pending = nil
        action = nil
    }

    private func run() {
        pending = nil
        let action = action
        self.action = nil
        action?()
    }
}
