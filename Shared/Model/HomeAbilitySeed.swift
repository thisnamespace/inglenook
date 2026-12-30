#if DEBUG
import CoreGraphics
import Foundation
import ImageIO
import InglenookCore
import UniformTypeIdentifiers

/// "-InglenookSeedFromHome" beside "-InglenookSeedHomeLink": the pretend home's films, downloads, garden and photos, to
/// look at on a simulator. Every title and person is invented, each picture is drawn here, and nothing is sent (rule 7).
@MainActor
enum HomeAbilitySeed {
    static let isOn = HomeLinkSeed.isLinked && HomeLinkSeed.arguments.contains("-InglenookSeedFromHome")
    static let isNew = HomeLinkSeed.arguments.contains("-InglenookSeedFromHomeNew")
    static let isAChilds = HomeLinkSeed.arguments.contains("-InglenookSeedFromHomeChild")

    static func fill(_ vault: inout Vault, home: inout PretendHome, now: Date) {
        home.things.also.formUnion(["abilities", "do", "logos"])
        home.abilities.isEmpty = HomeLinkSeed.isBare
        home.abilities.pictures = pictures
        // Four pages, as a longer list would have.
        home.abilities.perPage = 6

        let people = vault.profiles.people
        let adults = people.filter { $0.stage == .adult }, child = people.first { $0.stage == .child && $0.age(on: now, calendar: .current) != nil } ?? people.first { $0.stage == .child }
        vault.profiles.owner = isAChilds ? child?.id : vault.profiles.ownerProfile?.stage == .adult ? vault.profiles.owner : adults.first?.id
        vault.setHomeAbilities(.readWrite)
        guard !isNew else { return }
        let all = home.abilities.list.compactMap { one -> HomeAbility? in
            guard let data = try? JSONSerialization.data(withJSONObject: one) else { return nil }
            return try? JSONDecoder().decode(HomeAbility.self, from: data)
        }
        for ability in all { vault.homeAbilities.set(true, ability, at: now) }
        if let child { vault.homeAbilities.match("p-ella", to: child.id) }
        if let mine = vault.profiles.owner { vault.homeAbilities.match("p-sam", to: mine) }
        if let other = adults.first(where: { $0.id != vault.profiles.owner }) { vault.homeAbilities.match("p-robin", to: other.id) }
        vault.homeAbilities.keep(HomeFact(text: "\(child?.name ?? "Ella") likes animal programmes", sort: .watching, person: child?.id, at: now))
    }

    // MARK: Drawings

    static let pictures: [String: Data] = {
        var drawn: [String: Data] = [:]
        for name in ["film", "sea", "sun", "hill", "logo"] { drawn[name] = drawing(name) }
        return drawn
    }()

    /// A few plain shapes: a sky, a sea or a hill, and a sun.
    private static func drawing(_ name: String) -> Data? {
        let side = name == "logo" ? 96 : 320
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let full = CGRect(x: 0, y: 0, width: side, height: side), size = CGFloat(side)
        func fill(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) { context.setFillColor(CGColor(red: red, green: green, blue: blue, alpha: 1)) }
        fill(name == "film" ? 0.13 : 0.66, name == "film" ? 0.15 : 0.82, name == "film" ? 0.29 : 0.93)
        context.fill(full)
        fill(0.96, 0.75, 0.3)
        context.fillEllipse(in: CGRect(x: size * 0.58, y: size * 0.58, width: size * 0.26, height: size * 0.26))
        switch name {
        case "sea", "sun":
            fill(0.16, 0.45, 0.6)
            context.fill(CGRect(x: 0, y: 0, width: size, height: size * 0.36))
            fill(0.93, 0.85, 0.66)
            context.fill(CGRect(x: 0, y: 0, width: size, height: size * (name == "sun" ? 0.2 : 0.1)))
        case "hill":
            fill(0.35, 0.56, 0.32)
            context.fillEllipse(in: CGRect(x: -size * 0.2, y: -size * 0.5, width: size * 1.4, height: size * 0.9))
        default:
            fill(0.85, 0.87, 0.92)
            context.fillEllipse(in: CGRect(x: size * 0.16, y: size * 0.16, width: size * 0.36, height: size * 0.36))
        }
        guard let image = context.makeImage() else { return nil }
        // The home sends logos as PNG, and anything else may be either.
        guard name == "logo" else { return PictureSizing.jpeg(of: image, longestSide: side) }
        let data = NSMutableData()
        guard let file = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(file, image, nil)
        return CGImageDestinationFinalize(file) ? data as Data : nil
    }
}
#endif
