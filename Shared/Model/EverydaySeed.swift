#if DEBUG
import Foundation
import InglenookCore

/// "-InglenookSeedEveryday", with "-InglenookSeedWebSearch": two invented everyday answers, written as the events
/// Claude streams. One searches, then gives a list, a table and two sources; another follows it up. There is one about a
/// picture, and one that comes slowly.
enum EverydaySeed {
    /// - Parameter sent: the request's body. "Can you see the specs?" is answered from what it carried, so a flow sees
    ///   whether an earlier message went with the question.
    static func lines(for question: String, sent: Data? = nil) -> [String] {
        if question.localizedCaseInsensitiveContains("can you see the specs") {
            let carried = sent.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            return events(text: carried.contains("Ryzen") ? "Yes. You have a Ryzen in it." : "No, I can't see any specs in our conversation.", search: nil)
        }
        if question.localizedCaseInsensitiveContains("should I upgrade") {
            return events(text: "It depends on what you have now. What is in it?", search: nil)
        }
        if question.localizedCaseInsensitiveContains("which one") {
            return events(text: "The **thin** one. It is the quickest to make.", search: nil)
        }
        if question == AskAttachments.justWhat || question.localizedCaseInsensitiveContains("this picture") {
            return events(text: "It is an invented drawing of a blue square.", search: nil)
        }
        if question.localizedCaseInsensitiveContains("slowly") {
            return events(text: "The first part of a slow answer.", search: nil)
        }
        let long = """
        ## Pancakes

        Make the batter first, then rest it.

        1. Whisk flour, egg and milk.
        2. Rest for ten minutes.
        3. Cook in a hot pan.

        | Kind | Time |
        |---|---|
        | Thin | 15 minutes |
        | Fluffy | 25 minutes |

        - A little butter helps.
        """
        return events(text: long, search: "easy pancake recipe")
    }

    private static func events(text: String, search: String?) -> [String] {
        var events: [[String: Any]] = [["type": "message_start",
                                        "message": ["model": "claude-sonnet-5-6", "usage": ["input_tokens": 900, "output_tokens": 1]]]]
        if let search {
            let pages = [["type": "web_search_result", "url": "https://example.com/pancakes", "title": "Easy pancakes"],
                         ["type": "web_search_result", "url": "https://example.org/batter", "title": "Better batter"]]
            let input = (try? JSONSerialization.data(withJSONObject: ["query": search])).flatMap { String(data: $0, encoding: .utf8) } ?? ""
            events += [
                ["type": "content_block_start", "index": 0,
                 "content_block": ["type": "server_tool_use", "id": "srvtoolu_1", "name": "web_search", "input": [String: Any]()]],
                ["type": "content_block_delta", "index": 0, "delta": ["type": "input_json_delta", "partial_json": input]],
                ["type": "content_block_stop", "index": 0],
                ["type": "content_block_start", "index": 1,
                 "content_block": ["type": "web_search_tool_result", "tool_use_id": "srvtoolu_1", "content": pages]]
            ]
        }
        events += [
            ["type": "content_block_start", "index": 2, "content_block": ["type": "text", "text": ""]],
            ["type": "content_block_delta", "index": 2, "delta": ["type": "text_delta", "text": text]],
            ["type": "content_block_stop", "index": 2],
            ["type": "message_delta", "delta": ["stop_reason": "end_turn"], "usage": ["output_tokens": 120]],
            ["type": "message_stop"]
        ]
        return events.compactMap { event in
            (try? JSONSerialization.data(withJSONObject: event)).flatMap { String(data: $0, encoding: .utf8) }.map { "data: " + $0 }
        }
    }
}
#endif
