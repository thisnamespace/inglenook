import Foundation

// A first name that is part of a well-known name stays in a web search (rule 8, agreed 2 Jan 2027): "Percy Pig" is a sweet,
// whoever in the family is called Percy. Only the whole name counts, and never where someone the family knows is called that.

enum WellKnownNames {
    /// Sweets and food, shops, makers, characters, programmes and people everyone knows, in lower case.
    private static let all: [[String]] = """
    percy pig|percy pigs|colin the caterpillar|cuthbert the caterpillar|peppa pig|george pig|thomas the tank engine|thomas and friends|thomas cook|bob the builder|fireman sam
    postman pat|harry potter|charlie and the chocolate factory|charlie bigham's|charlie brown|ben and jerry's|ben and holly|jack wills|jack daniel's|john lewis|ted baker|paul smith
    tommy hilfiger|laura ashley|sophie la girafe|sophie the giraffe|alice in wonderland|matilda the musical|oliver bonas|oliver twist|james bond|max factor|max mara|max verstappen
    sam smith|taylor swift|ed sheeran|jamie oliver|joe wicks|mary berry|mary poppins|gordon ramsay|delia smith|nigella lawson|lily's kitchen|holly and ivy
    holland and barrett|marks and spencer|annabel karmel|ella's kitchen|ben's original|uncle ben's|aunt bessie's|hugo boss|ralph lauren|louis vuitton|henry hoover|henry vacuum|hetty hoover
    charles worthington|toby carvery|frankie and benny's|george foreman|millie's cookies|ben nevis|ben 10|victoria sponge|victoria station|victoria park|victoria plum|victoria line|elizabeth line
    bluey and bingo|dora the explorer|oscar the grouch|oscar mayer|angelina ballerina|annabelle doll
    baby annabell|george at asda|george asda|george home|freddie mercury|freddo frog|freddos|noah's ark|jacob's crackers|jacob's cream crackers|jacobs cream crackers|harvey nichols|hamleys bear
    stella mccartney|stella artois|ruby slippers|ruby wax|luke skywalker|leo messi|harry kane|harry styles|harry hill|horrid henry|dennis the menace|charlie and lola|lola and charlie|topsy and tim|biff chip and kipper
    frank green|stanley cup|stanley cups|stanley knife|stanley flask|stanley tumbler|arthur christmas|ivy league|isle of skye|florence and the machine|florence nightingale|martha stewart|wallace and gromit
    lewis capaldi|lewis hamilton|ryan air|ryan reynolds|evie magazine|edward scissorhands|edward jenner|archie comics|albert bartlett|albert hall|royal albert hall|alexander mcqueen|alexandra palace|alexandra park
    charlotte tilbury|emma bridgewater|emma mattress|eve mattress|simba mattress|cath kidston|kate spade|amelia earhart|amelia fang|elsa and anna|anna and elsa|isla fisher|isla bryson|phoebe waller-bridge|megan thee stallion
    """.split { $0 == "|" || $0.isNewline }.map { $0.split(separator: " ").map(String.init) }

    private static let byFirst = Dictionary(grouping: all.filter { !$0.isEmpty }, by: { $0[0] })

    /// How many words from here are a well-known name: 0 for none, or where the family has someone of that full name.
    static func length(at position: Int, in words: [String], entries: [SearchShield.NameEntry]) -> Int {
        func plain(_ word: String) -> String { SearchShield.folded(word).replacingOccurrences(of: "\u{2019}", with: "'") }
        guard words.indices.contains(position), let names = byFirst[plain(words[position])] else { return 0 }
        let rest = words[position...].map(plain)
        // "Percy Pig's" and "jack daniels" too.
        func same(_ heard: String, _ name: String) -> Bool {
            heard == name || heard.replacingOccurrences(of: "'", with: "") == name.replacingOccurrences(of: "'", with: "") || heard == name + "'s"
        }
        let found = names.filter { name in
            name.count > 1 && rest.count >= name.count && zip(rest, name).allSatisfy(same)
        }.max { $0.count < $1.count }
        guard let found else { return 0 }
        let isSomeone = entries.contains { entry in
            entry.words.count > 1 && found.count >= entry.words.count && zip(found, entry.words).allSatisfy(==)
        }
        return isSomeone ? 0 : found.count
    }
}
