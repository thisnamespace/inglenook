import Foundation

public struct TookTooLong: Error, Equatable, Sendable {
    public init() {}
}

/// A limit on work someone is waiting for on the screen.
public enum TimeLimit {
    /// What the work gives, or `TookTooLong` once the time is up. The work is asked to stop then, and whether it does or
    /// not nobody waits for it: what it gives later is dropped.
    public static func within<Value: Sendable>(_ limit: Duration, _ work: @escaping @Sendable () async throws -> Value) async throws -> Value {
        let first = FirstAnswer<Value>()
        let working = Task {
            do {
                let value = try await work()
                await first.give(.success(value))
            } catch {
                await first.give(.failure(error))
            }
        }
        let clock = Task {
            try? await Task.sleep(for: limit)
            await first.give(.failure(TookTooLong()))
        }
        defer {
            working.cancel()
            clock.cancel()
        }
        return try await first.wait()
    }
}

/// The first of several answers. The rest are dropped.
private actor FirstAnswer<Value: Sendable> {
    private var answer: Result<Value, any Error>?
    private var waiting: CheckedContinuation<Value, any Error>?

    func give(_ result: Result<Value, any Error>) {
        guard answer == nil else { return }
        answer = result
        waiting?.resume(with: result)
        waiting = nil
    }

    func wait() async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            if let answer { continuation.resume(with: answer) } else { waiting = continuation }
        }
    }
}
