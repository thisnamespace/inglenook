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

    /// An AI part joins only from the page that named its company, and then with the switch its own page would save.
    @Test func anAIPartWaitsForItsPage() {
        let ticked: Set<ConnectorID> = [.bookDetails, .storyBooks, .newStickers]
        let unread = ConnectionRun(ticked: ticked)
        #expect(unread.sources == [.bookDetails] && Set(unread.heldBack) == [.storyBooks, .newStickers])
        let run = ConnectionRun(ticked: ticked, explained: [.storyBooks, .fridgePhotos])
        #expect(run.sources == [.bookDetails, .storyBooks] && run.heldBack == [.newStickers])
        #expect(run.grant(for: .storyBooks, from: AccessPolicy()) == Grant(access: .read, cloudVisibility: .full))
        #expect(run.grant(for: .newStickers, from: AccessPolicy()) == Grant(access: .read))
    }

    @Test func thePageNamesEachCompanyAndWhatGoes() {
        #expect(Set(AIPart.all).isDisjoint(with: ConnectionRun.offered))
        #expect(AIPart.told([.weather, .news], questions: .claude).isEmpty)
        let told = AIPart.told([.webSearch, .newStickers, .storyPictures, .weather], questions: .openAI)
        #expect(told.map(\.title).sorted() == ["ChatGPT, from OpenAI", "Claude, from Anthropic", "Gemini, from Google"])
        #expect(told.first { $0.brain == .openAI }?.sources == [.webSearch])
        // An AI on the device isn't a company to name.
        #expect(AIPart.told([.webSearch, .storyBooks, .workoutPlans], questions: .onDevice).isEmpty)
        for id in AIPart.all { #expect(AIPart.sends(id) != ConnectorManifest.manifest(for: id).reads) }
    }

    @Test func anAIPartIsOfferedOnlyWithAKey() {
        var vault = Vault()
        #expect(AIPart.all.allSatisfy { !vault.mayOffer(aiPart: $0) })
        #expect(vault.aiKeyMissing(for: .newStickers) == .claude && vault.aiKeyMissing(for: .weather) == nil)
        vault.setBrainKey("sk-test-invented", for: .claude)
        #expect(vault.mayOffer(aiPart: .newStickers) && vault.aiKeyMissing(for: .newStickers) == nil)
        // A part of Use what we have, which is off.
        #expect(!vault.mayOffer(aiPart: .fridgePhotos))
        vault.policy.set(AIPart.grant(for: .newStickers), for: .newStickers)
        #expect(!vault.mayOffer(aiPart: .newStickers))
    }
}
