import Foundation

/// A list in a brain's reply, read a thing at a time (rule 13): one that can't be read is left out and the rest are kept,
/// a stray comma is no trouble, and a list cut off part-way keeps everything that had come whole.
public enum ListedReply {
    /// - Returns: nil when there is no such list in the reply, or nothing in it could be read, which is not the same as an
    ///   empty one.
    public static func items<Item: Decodable>(_ type: Item.Type, in key: String, of reply: String) -> [Item]? {
        guard let pieces = pieces(in: key, of: reply) else { return nil }
        let items = pieces.compactMap { piece in
            // In a list of its own, since a word by itself isn't a whole JSON file to every decoder.
            (try? JSONDecoder().decode([Item].self, from: Data("[\(piece)]".utf8)))?.first
                ?? (try? JSONDecoder().decode([Item].self, from: Data("[\(JSONScan.removingTrailingCommas(piece))]".utf8)))?.first
        }
        return items.isEmpty && !pieces.isEmpty ? nil : items
    }

    /// The JSON of each whole thing in the list.
    static func pieces(in key: String, of reply: String) -> [String]? {
        guard let start = opening(of: key, in: reply) else { return nil }
        var pieces: [String] = [], piece = "", depth = 0, inString = false, escaped = false
        func finish() {
            let whole = piece.trimmingCharacters(in: .whitespacesAndNewlines)
            if !whole.isEmpty { pieces.append(whole) }
            piece = ""
        }
        for character in reply[start...] {
            if inString {
                piece.append(character)
                if escaped { escaped = false } else if character == "\\" { escaped = true } else if character == "\"" { inString = false }
                continue
            }
            switch character {
            case "\"":
                inString = true
            case "[", "{":
                depth += 1
            case "]", "}":
                guard depth > 0 else {
                    finish()
                    return pieces
                }
                depth -= 1
            case "," where depth == 0:
                finish()
                continue
            default:
                break
            }
            piece.append(character)
        }
        // Cut off. The last one counts only if it was whole.
        if depth == 0, !inString { finish() }
        return pieces
    }

    /// Just after the bracket that opens the list. A reply that is the bare list counts too.
    private static func opening(of key: String, in reply: String) -> String.Index? {
        if let named = reply.range(of: "\"\(key)\"\\s*:\\s*\\[", options: .regularExpression) { return named.upperBound }
        let first = reply.replacingOccurrences(of: "```json", with: "").drop { $0.isWhitespace || $0 == "`" }.first
        return first == "[" ? reply.firstIndex(of: "[").map { reply.index(after: $0) } : nil
    }
}
