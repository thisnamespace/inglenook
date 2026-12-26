import Foundation
@testable import InglenookSpeech

/// A few entries copied from misaki's gold dictionaries (hexgrad, Apache-2.0), so the tests run with
/// no model files. The whole lists are in VoiceModel/ after scripts/fetch-voice-model.sh.
enum Fixtures {
    static let britishJSON = #"""
    {"half": "hˈɑːf", "past": "pˈɑːst", "water": "wˈɔːtə", "tomato": "təmˈɑːtQ", "schedule": "ʃˈɛdjuːl",
     "garage": "ɡˈaɹɑːʤ", "Tuesday": "tjˈuːzdA", "five": "fˈIv", "seven": "sˈɛvᵊn", "thirty": "θˈɜːti",
     "swimming": "swˈɪmɪŋ", "swim": "swˈɪm", "is": "ɪz", "at": "at", "on": "ɒn", "good": "ɡˈʊd",
     "morning": "mˈɔːnɪŋ", "now": "nˈW", "then": "ðˈɛn", "party": "pˈɑːti", "better": "bˈɛtə",
     "read": {"ADJ": "ɹˈɛd", "DEFAULT": "ɹˈiːd", "VBD": "ɹˈɛd", "VBN": "ɹˈɛd", "VBP": "ɹˈɛd"},
     "lead": "lˈiːd", "record": {"DEFAULT": "ɹˈɛkɔːd", "VERB": "ɹɪkˈɔːd"},
     "B": "bˈiː", "C": "sˈiː", "P": "pˈiː", "M": "ˈɛm", "A": "ˈA",
     "it": "ɪt", "not": "nˈɒt", "do": "dˈuː", "will": "wɪl", "rain": "ɹˈAn", "but": "bˌʌt",
     "bring": "bɹˈɪŋ", "coat": "kˈQt", "cannot": "kˈanɒt", "come": "kˈʌm", "you": "juː", "are": "ɑː",
     "car": "kˈɑː", "hard": "hˈɑːd", "after": "ˈɑːftə", "and": "and", "please": "plˈiːz", "hey": "hˈA"}
    """#
    static let americanJSON = #"""
    {"half": "hˈæf", "past": "pˈæst", "water": "wˈɔɾəɹ", "tomato": "təmˈAɾO", "schedule": "skˈɛʤˌul",
     "garage": "ɡəɹˈɑʒ", "Tuesday": "tˈuzdˌA", "five": "fˈIv", "seven": "sˈɛvᵊn", "thirty": "θˈɜɹɾi",
     "better": "bˈɛɾəɹ", "car": "kˈɑɹ", "hard": "hˈɑɹd", "party": "pˈɑɹɾi", "bath": "bˈæθ",
     "glass": "ɡlˈæs", "bottle": "bˈɑɾᵊl", "home": "hˈOm", "B": "bˈi", "C": "sˈi", "P": "pˈi", "M": "ˈɛm"}
    """#

    static var british: Pronunciations { try! Pronunciations(json: Data(britishJSON.utf8)) }
    static var american: Pronunciations { try! Pronunciations(json: Data(americanJSON.utf8)) }
    static var phonemizer: Phonemizer { Phonemizer(british: british, american: american) }

    /// Kokoro's vocabulary, as in its `vocab_index.json`.
    static let vocabulary: SpeechVocabulary = {
        let symbols: [(String, Int)] = [
            (";", 1), (":", 2), (",", 3), (".", 4), ("!", 5), ("?", 6), ("—", 9), ("…", 10), ("\"", 11), ("(", 12),
            (")", 13), ("“", 14), ("”", 15), (" ", 16), ("\u{0303}", 17), ("ʣ", 18), ("ʥ", 19), ("ʦ", 20), ("ʨ", 21),
            ("ᵝ", 22), ("ꭧ", 23), ("A", 24), ("I", 25), ("O", 31), ("Q", 33), ("S", 35), ("T", 36), ("W", 39),
            ("Y", 41), ("ᵊ", 42), ("a", 43), ("b", 44), ("c", 45), ("d", 46), ("e", 47), ("f", 48), ("h", 50),
            ("i", 51), ("j", 52), ("k", 53), ("l", 54), ("m", 55), ("n", 56), ("o", 57), ("p", 58), ("q", 59),
            ("r", 60), ("s", 61), ("t", 62), ("u", 63), ("v", 64), ("w", 65), ("x", 66), ("y", 67), ("z", 68),
            ("ɑ", 69), ("ɐ", 70), ("ɒ", 71), ("æ", 72), ("β", 75), ("ɔ", 76), ("ɕ", 77), ("ç", 78), ("ɖ", 80),
            ("ð", 81), ("ʤ", 82), ("ə", 83), ("ɚ", 85), ("ɛ", 86), ("ɜ", 87), ("ɟ", 90), ("ɡ", 92), ("ɥ", 99),
            ("ɨ", 101), ("ɪ", 102), ("ʝ", 103), ("ɯ", 110), ("ɰ", 111), ("ŋ", 112), ("ɳ", 113), ("ɲ", 114),
            ("ɴ", 115), ("ø", 116), ("ɸ", 118), ("θ", 119), ("œ", 120), ("ɹ", 123), ("ɾ", 125), ("ɻ", 126),
            ("ʁ", 128), ("ɽ", 129), ("ʂ", 130), ("ʃ", 131), ("ʈ", 132), ("ʧ", 133), ("ʊ", 135), ("ʋ", 136),
            ("ʌ", 138), ("ɣ", 139), ("ɤ", 140), ("χ", 142), ("ʎ", 143), ("ʒ", 147), ("ʔ", 148), ("ˈ", 156),
            ("ˌ", 157), ("ː", 158), ("ʰ", 162), ("ʲ", 164), ("↓", 169), ("→", 171), ("↗", 172), ("↘", 173), ("ᵻ", 177),
        ]
        return SpeechVocabulary(ids: Dictionary(uniqueKeysWithValues: symbols))
    }()

    /// The fetched files, if scripts/fetch-voice-model.sh has been run on this machine.
    static var modelFolder: URL? {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("VoiceModel")
        let gold = folder.appendingPathComponent("dictionaries/gb_gold.json")
        return FileManager.default.fileExists(atPath: gold.path) ? folder : nil
    }
}
