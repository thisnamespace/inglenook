import Foundation
import Testing
@testable import InglenookCore

@Suite("No raw tag or identifier reaches a person")
struct RawTagsTests {
    @Test(arguments: [("[reminders.create] Post a letter", "Post a letter"),
                      ("Saved that for you. [memories]", "Saved that for you."),
                      ("Swimming is at four [calendar 72B5F8D2-ED31-405B-9C1A-0123456789AB:237447d9-1111-2222-3333-444455556666].",
                       "Swimming is at four."),
                      ("I added it. [profiles.add]", "I added it.")])
    func tagsGo(raw: String, said: String) {
        #expect(RawTags.removed(from: raw) == said)
    }

    @Test(arguments: ["Sam swims on Tuesday (the late session).", "Pack the bag [family only].",
                      "[Swimming](https://example.com/calendar.create)", "Nothing on today."])
    func ordinaryWordsStay(words: String) {
        #expect(RawTags.removed(from: words) == words)
    }

    @Test func anActionThereIsNotIsNoticed() {
        #expect(RawTags.namesUnknownAction("Run calendar.run each week"))
        #expect(!RawTags.namesUnknownAction("Use calendar.create for each one, then see example.com"))
    }

    @Test func anOlderSkillReadsWithoutThem() throws {
        var vault = Vault()
        vault.skills = [Skill(draft: SkillDraft(name: "Clash check",
                                                instruction: "Check the week [calendar 72B5F8D2-ED31-405B-9C1A-0123456789AB]"),
                              status: .proposed, origin: .brain)]
        let opened = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(opened.skills.first?.draft.instruction == "Check the week")
    }
}
