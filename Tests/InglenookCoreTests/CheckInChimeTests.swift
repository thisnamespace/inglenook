import Foundation
import Testing
@testable import InglenookCore

@Suite("A check-in's chime")
struct CheckInChimeTests {
    private static let folder = RepositoryRulesTests.repo.appendingPathComponent("Assets/Chimes")

    private func checkIn() -> CheckIn {
        CheckIn(id: "one", subject: .own(question: "Have you had breakfast?"), start: 480, lastAsk: 600,
                created: Date(timeIntervalSince1970: 1_800_000_000))
    }

    @Test func theUsualSoundUntilOneIsChosen() throws {
        var checkIn = checkIn()
        #expect(checkIn.chime == nil)
        let older = try JSONEncoder().encode(checkIn)
        #expect(!String(decoding: older, as: UTF8.self).contains("chime"), "One saved before chimes still opens")
        #expect(try JSONDecoder().decode(CheckIn.self, from: older) == checkIn)
        checkIn.chime = .bowl
        #expect(try JSONDecoder().decode(CheckIn.self, from: JSONEncoder().encode(checkIn)).chime == .bowl)
    }

    @Test func oneFromANewerVersionPlaysTheUsualSoundAndIsKept() throws {
        var checkIn = checkIn()
        checkIn.chimeName = "chime-of-tomorrow"
        let read = try JSONDecoder().decode(CheckIn.self, from: JSONEncoder().encode(checkIn))
        #expect(read.chime == nil && read.chimeName == "chime-of-tomorrow")
    }

    /// The files iOS is asked for by name: there, small, and in the container it plays.
    @Test(arguments: CheckInChime.allCases)
    func eachHasItsSound(_ chime: CheckInChime) throws {
        let data = try Data(contentsOf: Self.folder.appendingPathComponent(chime.file))
        #expect(data.prefix(4) == Data("caff".utf8))
        #expect(data.count < 120_000, "Under three seconds, and far under iOS's thirty")
    }

    /// At the top of the bundle, not in a folder there: iOS looks nowhere else in it.
    @Test func bothAppsCarryThem() throws {
        let project = try String(contentsOf: RepositoryRulesTests.repo.appendingPathComponent("project.yml"), encoding: .utf8)
        #expect(project.components(separatedBy: "- path: Assets/Chimes\n        buildPhase: resources").count == 3)
    }
}
