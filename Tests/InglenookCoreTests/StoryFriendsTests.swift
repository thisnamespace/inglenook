import Foundation
import Testing
@testable import InglenookCore

struct StoryFriendsTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func friend(_ name: String = "Juno", drawing: UUID? = nil, madeBy: UUID? = nil) -> StoryFriend {
        var friend = StoryFriend(now: now)
        friend.say(name, to: .name)
        friend.drawing = drawing
        friend.madeBy = madeBy
        return friend
    }

    @Test func keepsWordsAsTheyWereSaid() throws {
        var book = StoryFriends.empty
        var friend = friend("  Mr Wobbel  ")
        friend.say("a hegdehog who can't never sit stil", to: .kind)
        try book.add(friend)
        #expect(book.friends.first?.name == "Mr Wobbel")
        #expect(book.friends.first?.kind == "a hegdehog who can't never sit stil")
    }

    @Test func askingStopsAtTheFirstUnansweredAndNeverFillsIn() {
        var friend = StoryFriend(now: now)
        #expect(FriendQuestions.next(for: friend) == .name)
        friend.say("Juno", to: .name)
        friend.say("   ", to: .kind)
        #expect(FriendQuestions.next(for: friend) == .kind)
        #expect(friend.answers == [.name: "Juno"])
        #expect(FriendQuestions.next(for: friend, start: .silly) == .pocket)
        for start in FriendQuestions.Start.allCases {
            #expect(Set(FriendQuestions.order(start)) == Set(StoryFriend.Question.allCases))
            #expect(FriendQuestions.order(start).count == StoryFriend.Question.allCases.count)
        }
    }

    @Test func dontKnowYetIsAnAnswer() throws {
        var friend = friend()
        friend.dontKnowYet(.kind)
        #expect(friend.isAnswered(.kind) && friend.answers[.kind] == nil)
        #expect(FriendQuestions.next(for: friend) == .wears)
        let read = try JSONDecoder().decode(StoryFriend.self, from: JSONEncoder().encode(friend))
        #expect(read == friend)
        friend.say("a fox", to: .kind)
        #expect(!friend.notYet.contains(.kind))
    }

    @Test func holdsItsLimits() throws {
        var book = StoryFriends.empty
        #expect(throws: StoryFriendProblem.nothingSaid) { try book.add(StoryFriend(now: now)) }
        #expect(throws: StoryFriendProblem.tooLong) { try book.add(friend(String(repeating: "a", count: 301))) }
        var many = friend()
        many.neverChanges = (1...9).map { "line \($0)" }
        #expect(throws: StoryFriendProblem.tooManyNeverChanges) { try book.add(many) }
        many.neverChanges = ["one red welly", "  "]
        many.remembers = (1...21).map { "line \($0)" }
        #expect(throws: StoryFriendProblem.tooManyRemembers) { try book.add(many) }
        for number in 1...StoryFriends.most { try book.add(friend("Friend \(number)")) }
        #expect(throws: StoryFriendProblem.tooMany) { try book.add(friend()) }
        let first = book.friends[0]
        #expect(throws: StoryFriendProblem.tooLong) { try book.change(first.id, now: now) { $0.remembers = [String(repeating: "b", count: 301)] } }
        #expect(book.friends[0] == first)
    }

    @Test func deletingAFriendLetsItsDrawingGo() throws {
        var book = StoryFriends.empty
        let drawing = UUID(), friend = friend(drawing: drawing)
        try book.add(friend)
        #expect(book.pictureIDs == [drawing])
        book.delete(friend.id)
        #expect(book.pictureIDs.isEmpty)
    }

    @Test func aDrawingIsNeverTidiedAway() throws {
        var vault = Vault.fresh
        let drawing = UUID()
        try vault.storyFriends.add(friend(drawing: drawing))
        #expect(vault.keptPictureIDs.contains(drawing))
        let later = now.addingTimeInterval(60 * 24 * 60 * 60)
        let first = PictureTidying.step(files: [drawing], kept: vault.keptPictureIDs, since: [:], now: now)
        let second = PictureTidying.step(files: [drawing], kept: vault.keptPictureIDs, since: first.since, now: later)
        #expect(second.delete.isEmpty)
        // The tidying as Inglenook opens must ask for all of them, not the collections' alone.
        #expect(try OutsideClearingSourceTests.source("Shared/Model/AppModel+Pictures.swift").contains("kept: vault.keptPictureIDs"))
    }

    @Test func deletingAPersonKeepsTheFriendAndDropsTheName() throws {
        var book = StoryFriends.empty
        let ella = UUID()
        try book.add(friend(madeBy: ella))
        book.forget(ella)
        #expect(book.friends.map(\.name) == ["Juno"])
        #expect(book.friends.first?.madeBy == nil)
    }

    @Test func oneUnreadableFriendLosesNoOther() throws {
        var book = StoryFriends.empty
        try book.add(friend("Juno"))
        var json = String(decoding: try JSONEncoder().encode(book), as: UTF8.self)
        json = json.replacingOccurrences(of: "{\"friends\":[", with: "{\"friends\":[{\"id\":7},")
        let read = try JSONDecoder().decode(StoryFriends.self, from: Data(json.utf8))
        #expect(read.friends.map(\.name) == ["Juno"])
        // A question from a newer version leaves the rest of the friend.
        let newer = json.replacingOccurrences(of: "\"name\":\"Juno\"", with: "\"name\":\"Juno\",\"shoes\":\"two\"")
        #expect(try JSONDecoder().decode(StoryFriends.self, from: Data(newer.utf8)).friends.map(\.name) == ["Juno"])
    }

    @Test func neverInACopyASyncOrAPrompt() throws {
        var vault = Vault.fresh
        try vault.storyFriends.add(friend())
        #expect(vault.forAnotherDevice().storyFriends == .empty)
        #expect(Vault.fresh.restoring(vault).storyFriends == .empty)
        #expect(vault.restoring(.fresh).storyFriends == vault.storyFriends)
        #expect(VaultSync.staysHere[.storyFriends] != nil)
        let connectors = try OutsideClearingSourceTests.source("Sources/InglenookCore/Connectors/Connectors.swift")
        #expect(!connectors.contains("storyFriends") && !connectors.contains("Story friends"))
        #expect(!(try OutsideClearingSourceTests.source("Sources/InglenookCore/StoryFriends/StoryFriends.swift").contains("contextItem")))
    }
}

struct StoryWorryTests {
    @Test(arguments: ["A dragon who is scared of the dark", "She's frightened of thunder and big storms", "The knight hit the dragon with a pillow",
                      "a wolf that eats all the toast", "their secret den", "Dad says she can't have a puppy"])
    func ordinaryScaryStoriesAreFine(_ words: String) {
        #expect(!StoryWorry.found(in: words))
    }

    @Test(arguments: ["the man hurts me", "She's scared of her uncle, scared of Uncle", "Don't tell Mum", "it's our little secret",
                      "I'm not allowed to tell", "I want to die"])
    func worryingWordsAreNoticed(_ words: String) {
        #expect(StoryWorry.found(in: words))
    }
}
