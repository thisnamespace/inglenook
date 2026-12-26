import Foundation
import InglenookCore
@testable import InglenookSpeech
import Testing

@Suite struct PronunciationsTests {
    @Test func britishAndAmericanFormsComeFromTheirOwnLists() {
        let words = Fixtures.phonemizer
        let expected: [(String, String, String)] = [
            ("tomato", "təmˈɑːtQ", "təmˈAɾO"), ("schedule", "ʃˈɛdjuːl", "skˈɛʤˌul"), ("garage", "ɡˈaɹɑːʤ", "ɡəɹˈɑʒ"),
            ("water", "wˈɔːtə", "wˈɔɾəɹ"), ("Tuesday", "tjˈuːzdA", "tˈuzdˌA"), ("half", "hˈɑːf", "hˈæf"),
        ]
        for (word, british, american) in expected {
            #expect(words.sounds(forWord: word, accent: .british) == british)
            #expect(words.sounds(forWord: word, accent: .american) == american)
        }
    }

    @Test func aWordsTagChoosesItsSound() {
        let list = Fixtures.british
        #expect(list.sounds(for: "read") == "ɹˈiːd")
        #expect(list.sounds(for: "read", tag: .pastTense) == "ɹˈɛd")
        #expect(list.sounds(for: "record", tag: .verb) == "ɹɪkˈɔːd")
        // A present-tense verb with no entry of its own takes the verb's.
        #expect(list.sounds(for: "record", tag: .presentVerb) == "ɹɪkˈɔːd")
        #expect(list.sounds(for: "record", tag: .noun) == "ɹˈɛkɔːd")
        #expect(list.sounds(for: "lead") == "lˈiːd")
    }

    @Test func knownWordsWithEndingsAreFound() {
        let list = Fixtures.british
        #expect(list.soundsWithEndings(for: "swims") == "swˈɪmz")
        #expect(list.soundsWithEndings(for: "parties") == "pˈɑːtiz")
        #expect(list.soundsWithEndings(for: "coats") == "kˈQts")
        #expect(list.soundsWithEndings(for: "rained") == "ɹˈAnd")
        #expect(list.soundsWithEndings(for: "brings") == "bɹˈɪŋz")
        #expect(list.soundsWithEndings(for: "Tuesday's") == "tjˈuːzdAz")
        #expect(list.soundsWithEndings(for: "zzyzx") == nil)
    }

    @Test func aWordOnlyInTheAmericanListIsMadeBritish() {
        let words = Fixtures.phonemizer
        #expect(words.sounds(forWord: "bath", accent: .british) == "bˈɑːθ")
        #expect(words.sounds(forWord: "glass", accent: .british) == "ɡlˈɑːs")
        #expect(words.sounds(forWord: "home", accent: .british) == "hˈQm")
        #expect(words.sounds(forWord: "bottle", accent: .british) == "bˈɑɾᵊl")
    }

    @Test func shortCapitalisedWordsAreSpeltOut() {
        let words = Fixtures.phonemizer
        #expect(words.sounds(forWord: "BBC", accent: .british) == "bˌiːbˌiːsˈiː")
        #expect(words.sounds(forWord: "PM", accent: .british) == "pˌiːˈɛm")
    }

    @Test func ourOwnWordsAreSaidOurWay() {
        let words = Fixtures.phonemizer
        #expect(words.sounds(forWord: "Inglenook", accent: .british) == "ˈɪŋɡᵊlnˌʊk")
        #expect(words.sounds(forWord: "Ingle", accent: .american) == "ˈɪŋɡᵊl")
    }

    @Test func aWordInNoListIsGuessedFromItsSpelling() {
        let rules = SpellingRules()
        #expect(rules.sounds(for: "mat") == "mˈæt")
        #expect(rules.sounds(for: "time") == "tˈIm")
        #expect(rules.sounds(for: "shop") == "ʃˈɑp")
        #expect(rules.sounds(for: "chip") == "ʧˈɪp")
        #expect(rules.sounds(for: "") == nil)
        // Always some sound, never a gap in the sentence.
        #expect(!Fixtures.phonemizer.sounds(forWord: "Brinsworth", accent: .british).isEmpty)
    }

    @Test func aGuesserIsAskedBeforeTheSpellingRules() {
        struct Fixed: WordGuesser {
            func sounds(for word: String) -> String? { "zˈɔɹb" }
        }
        var words = Fixtures.phonemizer
        words.guesser = Fixed()
        #expect(words.sounds(forWord: "Zorb", accent: .american) == "zˈɔɹb")
        // Made British: no r before a consonant.
        #expect(words.sounds(forWord: "Zorb", accent: .british) == "zˈɔːb")
    }

    @Test func aPassageKeepsItsPunctuationAndWeakForms() {
        let said = Fixtures.phonemizer.sounds(for: "Swimming is at half past five.", accent: .british)
        #expect(said == "swˈɪmɪŋ ɪz at hˈɑːf pˈɑːst fˈIv.")
        let the = Fixtures.phonemizer.sounds(for: "The party, the coat", accent: .british)
        #expect(the == "ðə pˈɑːti, ðə kˈQt")
    }

    @Test func tokensAreKokorosIdsBetweenBoundaries() {
        let ids = Fixtures.vocabulary.tokens(for: "hˈɑːf.")
        #expect(ids == [0, 50, 156, 69, 158, 48, 4, 0])
        // A sound the model doesn't know is left out, never sent as something else.
        #expect(Fixtures.vocabulary.tokens(for: "h✓") == [0, 50, 0])
    }

    @Test func theRealDictionariesLoadWhenFetched() throws {
        guard let folder = Fixtures.modelFolder else { return }
        let british = try Pronunciations(json: Data(contentsOf: folder.appendingPathComponent("dictionaries/gb_gold.json")))
        let american = try Pronunciations(json: Data(contentsOf: folder.appendingPathComponent("dictionaries/us_gold.json")))
        #expect(british.count > 80_000 && american.count > 80_000)
        let vocabulary = try SpeechVocabulary(json: Data(contentsOf: folder.appendingPathComponent("vocab_index.json")))
        let words = Phonemizer(british: british, american: american)
        let said = words.sounds(for: "Good morning! Swimming is at half past five on Tuesday.", accent: .british,
                                style: .crispAndCheerful)
        #expect(said.contains("hˈɑːf pˈɑːst"))
        #expect(!said.contains("ɹ "))
        // Every sound in the British list is one the model knows.
        let ids = vocabulary.tokens(for: said)
        #expect(ids.count == said.count + 2)
    }
}

@Suite struct SpokenNumbersTests {
    @Test func cardinalsAreBritish() {
        #expect(SpokenNumbers.cardinal(0) == "zero")
        #expect(SpokenNumbers.cardinal(21) == "twenty-one")
        #expect(SpokenNumbers.cardinal(123) == "one hundred and twenty-three")
        #expect(SpokenNumbers.cardinal(1005) == "one thousand and five")
        #expect(SpokenNumbers.cardinal(2_500_000) == "two million five hundred thousand")
        #expect(SpokenNumbers.cardinal(-4) == "minus four")
    }

    @Test func ordinals() {
        #expect(SpokenNumbers.ordinal(1) == "first")
        #expect(SpokenNumbers.ordinal(22) == "twenty-second")
        #expect(SpokenNumbers.ordinal(30) == "thirtieth")
        #expect(SpokenNumbers.ordinal(100) == "one hundredth")
    }

    @Test func timesAreReadAsWritten() {
        #expect(SpokenNumbers.expand("at 7:30") == "at seven thirty")
        #expect(SpokenNumbers.expand("at 7:05") == "at seven oh five")
        #expect(SpokenNumbers.expand("at 7:00") == "at seven o'clock")
        #expect(SpokenNumbers.expand("at 17:30") == "at five thirty P M")
        #expect(SpokenNumbers.expand("at 5.30pm") == "at five thirty P M")
        #expect(SpokenNumbers.expand("at 9am") == "at nine A M")
        #expect(SpokenNumbers.expand("at 00:15") == "at twelve fifteen A M")
    }

    @Test func moneyYearsAndTheRest() {
        #expect(SpokenNumbers.expand("£5.50") == "five pounds fifty")
        #expect(SpokenNumbers.expand("£1") == "one pound")
        #expect(SpokenNumbers.expand("50p") == "fifty p")
        #expect(SpokenNumbers.expand("in 2026") == "in twenty twenty-six")
        #expect(SpokenNumbers.expand("in 2005") == "in two thousand and five")
        #expect(SpokenNumbers.expand("1,500 people") == "one thousand five hundred people")
        #expect(SpokenNumbers.expand("3.5 miles") == "three point five miles")
        #expect(SpokenNumbers.expand("20% off") == "twenty per cent off")
        #expect(SpokenNumbers.expand("the 3rd") == "the third")
        #expect(SpokenNumbers.expand("3-4 days") == "three to four days")
        #expect(SpokenNumbers.expand("Sam & Ella") == "Sam and Ella")
    }
}

@Suite struct CrispAndCheerfulTests {
    let style = SpeakingStyle.crispAndCheerful

    @Test func theStarterSpeaksByItsRules() throws {
        let crisp = try #require(MadeVoice.starters.first { $0.name == SpeakingStyle.crispAndCheerfulName })
        #expect(SpeakingStyle.of(crisp) == .crispAndCheerful)
        // Settled with Michael at 17:31 UTC, 26 Dec 2026: Isabella 6 and Emma 5, at pace 1.0.
        #expect(crisp.pace == 1)
        #expect(crisp.parts == [MadeVoice.Part(.isabella, 6), MadeVoice.Part(.emma, 5)])
        let emma = try #require(MadeVoice.starters.first { $0.name == "Emma" })
        #expect(SpeakingStyle.of(emma) == .british)
        let heart = try #require(MadeVoice.starters.first { $0.name == "Heart" })
        #expect(SpeakingStyle.of(heart) == .plain)
    }

    @Test func britishWhateverVoicesAreInTheMix() {
        #expect(style.accent(for: .american) == .british)
        #expect(SpeakingStyle.plain.accent(for: .american) == .american)
    }

    @Test func everyTIsSounded() {
        #expect(style.sounds("bˈɛɾəɹ", spelling: "better") == "bˈɛtə")
        #expect(style.sounds("bˈɑʔᵊl", spelling: "bottle").contains("t"))
        #expect(!style.sounds("wˈɔTəɹ", spelling: "water").contains("T"))
        let said = Fixtures.phonemizer.sounds(for: "Better water.", accent: .american, style: style)
        #expect(!said.contains("ɾ") && !said.contains("ʔ"))
    }

    @Test func theBroadAOfHalfAndPast() {
        #expect(style.sounds("hˈæf", spelling: "half") == "hˈɑːf")
        #expect(style.sounds("pˈæst", spelling: "past") == "pˈɑːst")
        #expect(style.sounds("ˈæftəɹnˌun", spelling: "afternoon").hasPrefix("ˈɑːf"))
        // Not every short a: "cat" stays short (British a).
        #expect(style.sounds("kˈæt", spelling: "cat") == "kˈat")
    }

    @Test func noRBeforeAConsonantOrAtTheEnd() {
        #expect(style.sounds("kˈɑɹ", spelling: "car") == "kˈɑː")
        #expect(style.sounds("hˈɑɹd", spelling: "hard") == "hˈɑːd")
        #expect(style.sounds("θˈɜɹɾi", spelling: "thirty") == "θˈɜːti")
        // An r before a vowel stays: "very", "correct".
        #expect(style.sounds("vˈɛɹi", spelling: "very") == "vˈɛɹi")
        #expect(style.sounds("kəɹˈɛkt", spelling: "correct") == "kəɹˈɛkt")
    }

    @Test func fullWordsNotContractions() {
        #expect(style.text("It's raining, so don't forget your coat.").hasPrefix("It is raining"))
        #expect(style.text("Don't forget.") == "Do not forget.")
        #expect(style.text("I can't come and we'll see.") == "I cannot come and we will see.")
        #expect(style.text("It's been a long day.") == "It has been a long day.")
        #expect(style.text("She'd gone home.") == "She had gone home.")
        #expect(style.text("I'm here and they're there.") == "I am here and they are there.")
        #expect(style.text("It's late, isn't it?") == "It is late, is it not?")
        // A possessive is not a contraction.
        #expect(style.text("Ella's party") == "Ella's party")
        // Other voices keep contractions.
        #expect(SpeakingStyle.british.text("It's late.") == "It's late.")
    }

    @Test func atMostOneExclamationMark() {
        #expect(style.text("Good morning! Lovely day! Off we go!") == "Good morning! Lovely day. Off we go.")
    }

    @Test func aDashBeforeABriskTurn() {
        #expect(style.text("It may rain, but bring a coat.") == "It may rain — but bring a coat.")
        #expect(style.text("Swimming is at five, so leave by half four.") == "Swimming is at five — so leave by half four.")
        #expect(style.text("Sam, Ella and Joe") == "Sam, Ella and Joe")
    }
}
