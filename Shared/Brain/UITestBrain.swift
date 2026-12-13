#if DEBUG
import Foundation
import InglenookCore

/// Stands in for Apple's on-device model while UI tests run, so a flow gets the same answer every
/// time, on a simulator with or without the model. Debug builds only, and only with
/// `-InglenookUITestMode`, which already means a throwaway key and no disk writes.
///
/// It replaces the model and nothing after it. The reply is read by `BrainReply.parse`, as a cloud
/// brain's is, and goes on through `AppModel.ask`: every action still passes `ActionValidator`
/// against the grant, and still waits for Confirm where it must (AGENTS.md rule 4).
enum UITestBrain {
    enum Mode: String {
        /// As on a phone that can't run Apple's model: Ask shows Quick add.
        case none
        /// Answers from the script the test passed in.
        case scripted
    }

    /// Nil outside UI tests, and in a UI test that didn't ask for a stand-in.
    static let mode: Mode? = {
        let process = ProcessInfo.processInfo
        guard process.arguments.contains("-InglenookUITestMode") else { return nil }
        return process.environment["InglenookUITestBrain"].flatMap(Mode.init(rawValue:))
    }()

    /// Words to look for in the question, each with the reply to give, as the JSON a brain returns.
    private static let script: [String: String] = {
        guard let text = ProcessInfo.processInfo.environment["InglenookUITestBrainScript"],
              let data = text.data(using: .utf8),
              let script = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return script
    }()

    /// - Parameter prompt: what `PromptBuilder.user` wrote: the context, then the question.
    static func reply(to prompt: String) -> BrainReply {
        let question = prompt.components(separatedBy: "Question: ").last ?? ""
        guard let answer = script.first(where: { question.localizedCaseInsensitiveContains($0.key) })?.value else {
            return BrainReply(reply: "The test has no answer for that question.")
        }
        return BrainReply.parse(filled(answer, from: prompt))
    }

    /// Swaps each `{{id:Title}}` for the id of the context item with that title, as a model would
    /// copy it from the context. A title that isn't in the context is left as it is, so the
    /// action names something Inglenook can't find.
    private static func filled(_ answer: String, from prompt: String) -> String {
        var result = answer
        // One context line is "[source id] title | when | detail".
        for line in prompt.split(whereSeparator: \.isNewline) where line.hasPrefix("[") {
            guard let close = line.range(of: "] "),
                  let space = line[..<close.lowerBound].firstIndex(of: " ") else { continue }
            let id = line[line.index(after: space)..<close.lowerBound]
            let title = line[close.upperBound...].components(separatedBy: " | ").first ?? ""
            result = result.replacingOccurrences(of: "{{id:\(title)}}", with: String(id))
        }
        return result
    }
}
#endif
