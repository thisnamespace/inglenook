import Foundation

// Where the picture for a place comes from (Michael, 30 Dec 2026: "Should we not grab the logos and bundle them with
// the app?"). A build made on a Mac that has run scripts/fetch-company-logos.py comes with the logos of the fixed list
// (`KnownPlaces`), so the phone asks nobody and needs no switch. They are never in the repository.

/// One place to look for a picture. What isn't found falls to the next, and in the end to the tile.
public enum LogoSource: Sendable, Equatable {
    /// The person's own choice for this place, as it is kept.
    case chosen(Data)
    /// In the app itself, by the company's id on the list.
    case bundled(String)
    /// Collected from the family's own home, if that was switched on, by the same id (`HomeLogos`).
    case fromHome(String)
    /// Got by Company logos, if that was ever switched on, by the same id.
    case downloaded(String)
}

extension PlaceFace {
    /// Where to look for its picture, best first: the one order, for every screen. Empty for a symbol the person chose.
    public func sources(look: PlaceLook?, bundled: Set<String>, home: Bool = false, downloads: Bool) -> [LogoSource] {
        if let picture = look?.picture { return [.chosen(picture)] }
        guard look?.tile == nil, let id = domain else { return [] }
        var places: [LogoSource] = bundled.contains(id) ? [.bundled(id)] : []
        if home { places.append(.fromHome(id)) }
        if downloads { places.append(.downloaded(id)) }
        return places
    }
}

/// The logos a build comes with.
public enum BundledLogos {
    /// In the app's resources (project.yml).
    public static let folder = "CompanyLogos"

    /// Whose are there, from the names in the folder. Any other file is passed over.
    public static func ids(among names: [String]) -> Set<String> {
        let names = Set(names)
        return Set(KnownPlaces.all.map(\.id).filter { names.contains($0 + ".png") })
    }

    /// A company's file. The name is made from the list's own id and never from what was asked for, so nothing typed or
    /// on a statement can lead anywhere else.
    public static func file(for id: String) -> String? {
        KnownPlaces.all.first { $0.id == id }.map { $0.id + ".png" }
    }
}
