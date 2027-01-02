import Testing
@testable import InglenookCore

/// Sources in bunches (2 Jan 2027).
@Suite("Connections in groups")
struct ConnectionGroupTests {
    @Test func everySourceIsInOneGroup() {
        let sorted = ConnectionGroup.sorted(ConnectorID.allCases)
        #expect(sorted.map(\.group) == ConnectionGroup.allCases)
        #expect(sorted.flatMap(\.sources).count == ConnectorID.allCases.count)
    }

    /// Whatever sends a picture, a story or a question to an AI, or needs a key, keeps its own page, which says what goes.
    @Test func onlyWhatNeedsNothingElseJoinsARun() {
        let alone: Set<ConnectorID> = [.webSearch, .foodPhotos, .fridgePhotos, .newStickers, .storyBooks, .storyPictures, .workoutPlans, .askPictures,
                                       .productPictures, .placeSorting, .placeLogos, .companyLogos, .gmail, .nationalRail, .homeAssistant, .family]
        #expect(alone.isDisjoint(with: ConnectionRun.offered))
        for id in ConnectionRun.lookUps {
            let manifest = ConnectorManifest.manifest(for: id)
            #expect(manifest.hosts.count == 1 && manifest.maxCloudVisibility == .none && manifest.reads.hasPrefix("Nothing of yours"))
        }
    }

    @Test func aGroupSaysHowItStands() {
        #expect(ConnectionGroup.standing(on: 0, of: 4) == "Off" && ConnectionGroup.standing(on: 2, of: 4) == "2 of 4 on")
        #expect(ConnectionGroup.standing(on: 4, of: 4) == "All on" && ConnectionGroup.standing(on: 1, of: 1) == "On")
    }
}
