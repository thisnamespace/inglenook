import Foundation
import InglenookCore

/// `shield-eval probe "text" ...` prints what the model finds, for looking at by hand.
func probe(_ texts: [String]) async {
    for text in texts {
        do {
            let result = try await ShieldOnDevice.clean(text)
            print("\(text) → \(result.found.map { "\($0.text) [\($0.detail.rawValue)]" })")
        } catch {
            print("\(text) → error \(error)")
        }
    }
}
