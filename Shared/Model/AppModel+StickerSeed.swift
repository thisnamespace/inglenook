#if DEBUG
import Foundation
import InglenookCore

/// Percy's invented stickers: "-InglenookSeedStickers" beside "-InglenookSeedBoard", in a UI test's throwaway
/// vault only (rule 7). With "-InglenookSeedQuiet" too, stickers are on and nothing has been earned yet.
/// "-InglenookOpenSettings" opens `stickers` (Percy's theme and frame), `stickersheet` (the sheet, for two
/// chores), `stickerschosen` or `newstickers`.
enum StickerSeed {
    static let isOn = BoardSeed.isOn && ProcessInfo.processInfo.arguments.contains("-InglenookSeedStickers")

    static func vault(_ fresh: Vault, now: Date) -> Vault {
        var vault = fresh
        vault.stars.on = true
        if !vault.stars.people.contains("Percy") { vault.stars.people.append("Percy") }
        vault.stickers.setAsks(true, for: "Percy")
        vault.setBrainKey("not-a-real-key", for: .claude)
        vault.policy.set(Grant(access: .read), for: .newStickers)
        guard !BoardSeed.isQuiet else { return vault }
        vault.stickers.setTheme(.meadow, for: "Percy", at: now)
        vault.stickers.setNeeded(6, for: "Percy", at: now)
        let picked = ["unicorn", "octopus", "rocket", "unicorn"]
        for (award, sticker) in zip(vault.stars.awards.filter { $0.person == "Percy" }, picked) {
            vault.stickers.place(sticker, person: "Percy", choreID: award.choreID, day: award.day, at: now.addingTimeInterval(-3_600))
        }
        if let drawing { vault.stickers.keep(DrawnSticker(words: "a purple dragon", drawing: drawing, at: now)) }
        return vault
    }

    static var asks: [StickerDesk.Ask] {
        let day = StarBook.stamp(Date(), calendar: .current)
        return [("seed-fish", "Feed the fish"), ("seed-room", "Tidy the room")].map {
            StickerDesk.Ask(id: $0.0, person: "Percy", title: $0.1, externalID: nil, day: day)
        }
    }

    /// A dragon in plain shapes, read as one from Claude is.
    static let drawing: StickerDrawing? = {
        let text = """
        {"shapes": [
          {"type": "path", "d": "M30 60 Q8 50 12 30 Q24 44 36 48 Z", "fill": "#5B21B6"},
          {"type": "path", "d": "M70 60 Q92 50 88 30 Q76 44 64 48 Z", "fill": "#5B21B6"},
          {"type": "ellipse", "cx": 50, "cy": 66, "rx": 24, "ry": 22, "fill": "#7B3FE4", "stroke": "#000000", "stroke-width": 2},
          {"type": "ellipse", "cx": 50, "cy": 72, "rx": 13, "ry": 14, "fill": "#E9D5FF"},
          {"type": "circle", "cx": 50, "cy": 36, "r": 18, "fill": "#7B3FE4", "stroke": "#000000", "stroke-width": 2},
          {"type": "polygon", "points": "38,22 42,8 47,19", "fill": "#FFCC00"},
          {"type": "polygon", "points": "62,22 58,8 53,19", "fill": "#FFCC00"},
          {"type": "circle", "cx": 43, "cy": 34, "r": 4, "fill": "#FFFFFF"},
          {"type": "circle", "cx": 57, "cy": 34, "r": 4, "fill": "#FFFFFF"},
          {"type": "circle", "cx": 43, "cy": 35, "r": 2, "fill": "#000000"},
          {"type": "circle", "cx": 57, "cy": 35, "r": 2, "fill": "#000000"},
          {"type": "path", "d": "M43 44 Q50 50 57 44", "fill": "none", "stroke": "#000000", "stroke-width": 2}
        ]}
        """
        return try? StickerDrawing(json: Data(text.utf8))
    }()
}
#endif
