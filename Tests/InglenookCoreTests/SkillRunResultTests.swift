import Foundation
import Testing
@testable import InglenookCore

/// A scheduled skill's last answer, or why it couldn't run, as Today shows it.
@Suite("Skill results on Today")
struct SkillRunResultTests {
    let start = Date(timeIntervalSince1970: 1_796_000_000)

    func skill(_ name: String, _ status: Skill.Status = .approved) -> Skill {
        Skill(draft: SkillDraft(name: name, instruction: "Check next week for clashes", schedule: .manual), status: status, origin: .user)
    }

    @Test func theNewestResultForEachSkillIsKept() {
        let weekly = skill("Sunday clash check")
        var results: [SkillRunResult] = []
        SkillRuns.record(.failed(weekly, problem: "The brain couldn't be reached.", at: start), in: &results)
        SkillRuns.record(.answered(weekly, reply: "No clashes next week.", proposed: 0, sentTo: "Claude",
                                   at: start.addingTimeInterval(60)), in: &results)
        #expect(results.count == 1)
        #expect(results[0].answer == "No clashes next week.")
        #expect(!results[0].failed)
        #expect(results[0].sentTo == "Claude")
    }

    @Test func anErrorIsShownAsAProblem() {
        let weekly = skill("Sunday clash check")
        let result = SkillRunResult.failed(weekly, problem: "  ", at: start)
        #expect(result.failed)
        #expect(result.problem == "It couldn't run.")
        #expect(result.answer == nil)
    }

    @Test func aRunWithNoWordsStillSaysWhatHappened() {
        let weekly = skill("Sunday clash check")
        #expect(SkillRunResult.answered(weekly, reply: " ", proposed: 2, sentTo: nil, at: start).answer
                == "Its changes are waiting for you.")
        #expect(SkillRunResult.answered(weekly, reply: "", proposed: 0, sentTo: nil, at: start).answer
                == "It ran, and had nothing to say.")
    }

    /// A skill deleted or paused since it ran no longer shows; the rest show newest first.
    @Test func onlySkillsStillRunningShowNewestFirst() {
        let a = skill("Sunday clash check"), b = skill("Bin reminder"), c = skill("Paused one", .paused)
        var results: [SkillRunResult] = []
        SkillRuns.record(.answered(a, reply: "First", proposed: 0, sentTo: nil, at: start), in: &results)
        SkillRuns.record(.answered(b, reply: "Second", proposed: 0, sentTo: nil, at: start.addingTimeInterval(60)), in: &results)
        SkillRuns.record(.answered(c, reply: "Third", proposed: 0, sentTo: nil, at: start.addingTimeInterval(120)), in: &results)
        let gone = skill("Deleted")
        SkillRuns.record(.answered(gone, reply: "Fourth", proposed: 0, sentTo: nil, at: start.addingTimeInterval(180)), in: &results)
        #expect(SkillRuns.shown(results, skills: [a, b, c]).map(\.answer) == ["Second", "First"])
    }
}
