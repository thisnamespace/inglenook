#if DEBUG
import Foundation
import InglenookCore

/// A pretend home for looking at the link's screens, beside "-InglenookUITestMode -InglenookSeedBoard
/// -InglenookHomeLink YES". It is played on this device (`PretendHome`), so nothing is sent anywhere, and it
/// is only in a debug build (rule 7).
///
/// - "-InglenookSeedHomeOffer": not linked yet, with the code the pretend home shows already pasted.
/// - "-InglenookSeedHomeLink": linked to it, with everything chosen, a line and a chore ticked at home, and
///   something added there that waits for a yes.
/// - Neither: not linked, with nothing pasted.
///
/// - "-InglenookSeedHomeControl" beside "-InglenookSeedHomeLink": control is on too, with a small invented home.
///   "-InglenookFaceID no" is Face ID failing. The children's charts and two rooms to warm are there as well, and with
///   "-InglenookSeedHomeBare" this phone may have them and there are none.
/// - "-InglenookSeedSpoken" beside "-InglenookSeedHomeLink": Spoken at home is on, with a few invented questions waiting.
///
/// - "-InglenookSeedFromHome" beside "-InglenookSeedHomeLink": what the home can do through the services it holds, all of it
///   said yes to (`HomeAbilitySeed`). With "-InglenookSeedHomeBare" it offers nothing, with "-InglenookSeedFromHomeNew"
///   nothing has been said yes to yet, and with "-InglenookSeedFromHomeChild" the phone is a child's.
///
/// "-InglenookOpenSettings" also opens `fromhome`, `fromhomeread` and `fromhomechange` for one ability of each sort,
/// `homepeople`, `homephotos`, `homethisday`, `homealbums` and `homeremember`.
/// "-InglenookOpenSettings" opens `homelink`, `homelinknext` for See exactly what goes, `homecontrol` for the rooms,
/// `homeautomations`, `homecharts`, `homechart`, `homechores` and `homepresents` for one child's, `homestickers`,
/// `homestays`, `homepins` (`HomePinSeed`) and `spokenathome`.
@MainActor
enum HomeLinkSeed {
    static let arguments = ProcessInfo.processInfo.arguments
    static let isLinked = BoardSeed.isOn && arguments.contains("-InglenookSeedHomeLink")
    static let hasOffer = BoardSeed.isOn && arguments.contains("-InglenookSeedHomeOffer")

    static let controls = isLinked && arguments.contains("-InglenookSeedHomeControl")
    static let isBare = arguments.contains("-InglenookSeedHomeBare")
    static let hasSpoken = isLinked && arguments.contains("-InglenookSeedSpoken")
    static let faceIDSaysNo: Bool = {
        guard let flag = arguments.firstIndex(of: "-InglenookFaceID"), flag + 1 < arguments.count else { return false }
        return arguments[flag + 1] == "no"
    }()

    static var home = PretendHome(away: "http://100.64.0.10:8123", until: Date().addingTimeInterval(5 * 60))

    static var offer: String { hasOffer ? (try? home.offer()) ?? "" : "" }

    static let calendars = [
        DeviceSources.CalendarInfo(id: "seed-family", title: "Home", account: "iCloud"),
        DeviceSources.CalendarInfo(id: "seed-percy", title: "Percy", account: "iCloud"),
        DeviceSources.CalendarInfo(id: "seed-sam", title: "Sam", account: "iCloud"),
    ]

    /// The seeded vault, linked as a tap on Link would, by the same messages.
    static func vault(_ fresh: Vault, now: Date = Date()) -> Vault {
        var vault = fresh
        for name in ["Milk", "Bread", "Washing powder"] { vault.meals.list.add(name, reason: .added(by: nil), at: now) }
        let keys = HomeLinkKeys.make(), phone = UUID().uuidString.lowercased()
        guard isLinked, let text = try? home.offer(), let offer = try? HomeLinkOffer.read(text, now: now),
              let mine = try? keys.publicKeys(), let ask = try? HomeLinkAsk.link(code: offer.code, phoneName: "iPhone", keys: mine),
              let message = try? HomeLinkSeal.seal(ask, .toHome, kind: .link, phone: phone, n: 1, at: now, to: offer.home, by: keys),
              let body = try? HomeLink.request(message, to: offer.address).httpBody,
              let answer = try? home.answer(path: message.kind.path, body: body, now: now),
              var link = try? HomeLinkState.linked(by: answer, to: message, offer: offer, keys: keys, at: now) else { return vault }
        link.choose { $0 = HomeLinkChoices(calendars: ["seed-family", "seed-percy"], meals: true, chores: true, shopping: true) }
        if hasSpoken { link.spoken.setOn(true) }
        vault.setHomeLink(link)
        // After anything this phone notices as it opens, so the tick is the newest.
        let later = now.addingTimeInterval(10 * 60)
        home.happen("shopping.tick", "bread", at: later)
        home.happen("shopping.add", "add-1", at: later, text: "Oat milk")
        if controls {
            home.things = PretendHome.seaview(now: now)
            home.things.also = ["charts", "visitors", "pin"]
            if !isBare { home.extras = PretendExtras.seaview(now: now) }
            home.extras.pins = HomePinSeed.pins(isBare: isBare)
            // So that what is written on the flyer is offered.
            if HomePinSeed.opensSheet { vault.policy.set(Grant(access: .read), for: .capture) }
            vault.policy.set(Grant(access: .readWrite), for: .homeControl)
        }
        // Both are only for an adult's own phone.
        if controls || arguments.contains("-InglenookSeedSpoken") || arguments.contains("-InglenookSeedHomeAdult"), vault.profiles.ownerProfile == nil {
            vault.profiles.owner = vault.profiles.people.first { $0.stage == .adult }?.id
        }
        home.things.also.insert("spoken")
        if HomeAbilitySeed.isOn { HomeAbilitySeed.fill(&vault, home: &home, now: now) }
        if hasSpoken, !isBare {
            for (question, answer, room, minutes) in [("How long do you boil an egg?", "About eight minutes for a hard one.", "Kitchen", 25.0),
                                                      ("Will it rain tomorrow?", "Yes, from about eleven until three.", "Lounge", 90), ("Tell me a joke", "What do you call a sleeping dinosaur? A dino-snore.", "Kitchen", 26 * 60)] {
                try? home.say(question, answer, room: room, at: now.addingTimeInterval(-minutes * 60))
            }
        }
        return vault
    }
}
#endif
