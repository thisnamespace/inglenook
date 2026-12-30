#if DEBUG
import Foundation
import InglenookCore

/// An invented chat: "-InglenookSeedFamilyChat" beside "-InglenookSeedBoard", in a UI test's throwaway vault only (rule 7).
/// Sam and Robin are in a family, and Sam's phone is this one. They want a new hoover: two messages, an answer, two options
/// with what each thinks, and one of Robin's that hasn't been read. A past conversation of Sam's is there to turn into a
/// chat, with a price in it to be warned about. "-InglenookSeedFamilyChatEmpty" beside it is the same with no chats, and
/// "-InglenookSeedFamilyChatOff" with the chat still switched off. "-InglenookSeedFamilyChatChosen" has one of the options
/// chosen, and "-InglenookSeedFamilyChatYes" is Robin's yes to a company, waiting for Sam's.
/// "-InglenookOpenSettings" opens `familychats`, `familychat`, `familychatoption`, `familychatstart` or `familychatabout`.
/// Nothing is sent: a UI test's chat never syncs.
enum FamilyChatSeed {
    private static func has(_ flag: String) -> Bool { ProcessInfo.processInfo.arguments.contains(flag) }
    static let isOn = BoardSeed.isOn && has("-InglenookSeedFamilyChat")
    /// The past conversation that can become a chat.
    nonisolated(unsafe) static var conversation = UUID()

    static func vault(_ fresh: Vault, now: Date) -> Vault {
        var vault = fresh
        guard let sam = vault.profiles.people.first(where: { $0.name == "Sam" }) else { return vault }
        MultiDevice.debugOverride = true
        vault.profiles.owner = sam.id
        vault.policy.set(Grant(access: .read), for: .family)
        vault.app.keepConversations = .oneWeek
        let robin = FamilyMember(name: "Robin", colour: .teal, devices: [FamilyDevice(name: "Robin's iPhone", publicKey: FamilyDeviceKey().publicKey)])
        guard var replica = try? FamilyReplica.start(memberName: "Sam", colour: .orange, deviceName: "Sam's iPhone", now: now) else { return vault }
        try? replica.share(.member(robin), now: now)
        vault.family = FamilyState(replica: replica)
        guard !has("-InglenookSeedFamilyChatOff") else { return vault }
        vault.family?.setSharingChat(true)
        let before = KeptThread(touchedAt: now.addingTimeInterval(-7_200), exchanges: [
            KeptExchange(question: "Which hoovers are good on stairs?", reply: "A light cordless one is easiest to carry up them."),
            KeptExchange(question: "Is £95 a fair price for one?", reply: "It's about what a small one costs."),
        ])
        if let kept = vault.conversations.add(before, keep: .oneWeek, now: now) { conversation = kept }
        guard !has("-InglenookSeedFamilyChatEmpty"), let started = vault.family?.replica else { return vault }
        replica = started
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        guard let chat = try? replica.startChat(title: "We need a new hoover", keep: .oneWeek, now: ago(90)) else { return vault }
        _ = try? replica.say("We need a new hoover. The old one has given up on the stairs.", in: chat, now: ago(89))
        replica.invent("Something light, please. I'm the one who carries it up.", from: robin.id, in: chat, at: ago(80))
        _ = try? replica.say("Ingle, what should we look for?", in: chat, now: ago(70))
        _ = try? replica.say("Look for one under three kilos with a brush that stands up to pet hair. A cordless one is easier on stairs, though it runs for less time.",
                             in: chat, isAnswer: true, brain: .onDevice, now: ago(69))
        let red = try? replica.addOption(ChatOptionDraft(name: "The red one", price: "£120", line: "Two and a half kilos, with a spare battery",
                                                         link: "https://www.example.com/hoovers/red"), in: chat, now: ago(40))
        let grey = try? replica.addOption(ChatOptionDraft(name: "The grey one", price: "£80", line: "Has a cord"), in: chat, now: ago(38))
        if let red, let grey {
            replica.inventView(of: red, by: robin.id, likes: true, in: chat, at: ago(20))
            replica.inventView(of: grey, by: robin.id, likes: false, in: chat, at: ago(19))
            if has("-InglenookSeedFamilyChatChosen") { try? replica.choose(red, in: chat, now: ago(5)) }
        }
        replica.invent("The red one looks good to me.", from: robin.id, in: chat, at: ago(18))
        if has("-InglenookSeedFamilyChatYes") { replica.inventYes(to: .claude, by: robin.id, in: chat, at: ago(10)) }
        vault.family?.replica = replica
        return vault
    }
}
#endif
