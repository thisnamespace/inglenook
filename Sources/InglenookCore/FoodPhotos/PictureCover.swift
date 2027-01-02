import Foundation

// What is covered in a picture on this device before it may go to Claude (rule 8, agreed 2 Jan 2027). A face, a page of
// writing, a screen or a code is painted over and the rest of the picture goes, where it used to be refused whole. The
// covered picture is checked again from the start: whatever is still found stops it, or is asked about, as it always was.
// Vision finds the places, on the device, and this decides which of them are covered. To be tuned on a phone.

/// A place in a picture, as shares of its width and height from the bottom left, as Vision gives them.
public struct SeenBox: Sendable, Equatable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var isUsable: Bool { [x, y, width, height].allSatisfy(\.isFinite) && width > 0 && height > 0 }

    /// A little larger on every side, and no larger than the picture.
    public func grown(by share: Double) -> SeenBox {
        let left = max(0, x - width * share), bottom = max(0, y - height * share)
        let right = min(1, x + width * (1 + share)), top = min(1, y + height * (1 + share))
        return SeenBox(x: left, y: bottom, width: max(0, right - left), height: max(0, top - bottom))
    }

    /// The top third, where a head is.
    var head: SeenBox { SeenBox(x: x, y: y + height * 2 / 3, width: width, height: height / 3) }

    func holdsMiddle(of other: SeenBox) -> Bool {
        let across = other.x + other.width / 2, up = other.y + other.height / 2
        return across >= x && across <= x + width && up >= y && up <= y + height
    }
}

/// What was painted over in a picture.
public enum PictureCovered: String, CaseIterable, Sendable, Hashable {
    case face, page, screen, code, secret

    var name: String {
        switch self {
        case .face: "a face"
        case .page: "some writing"
        case .screen: "a screen"
        case .code: "a code"
        case .secret: "a security code or a card number"
        }
    }

    /// "Inglenook covered a face and a code on this device, so Claude can't see them." Nil when nothing was.
    public static func words(_ covered: Set<PictureCovered>) -> String? {
        let names = allCases.filter(covered.contains).map(\.name)
        guard let last = names.last else { return nil }
        let list = names.count == 1 ? last : names.dropLast().joined(separator: ", ") + " and " + last
        return "Inglenook covered \(list) on this device, so Claude can't see \(names.count == 1 ? "it" : "them")."
    }
}

public enum PictureCover {
    public enum Use: Sendable {
        /// A meal, a fridge or a cupboard: a page or a screen is covered too.
        case food
        /// A picture a person asks about. A page of writing is often what they are asking about, so it is asked about instead.
        case question
    }

    /// More than this much of a picture covered leaves nothing worth asking about.
    public static let most = 0.85

    /// The places to paint over, and what they hold. Nothing when a check didn't run, which stops the picture anyway.
    public static func places(_ findings: FoodPhotoFindings, for use: Use, leavingFaces: Bool = false) -> (boxes: [SeenBox], covers: Set<PictureCovered>) {
        guard let faces = findings.faces, let people = findings.people, let codes = findings.codes, let text = findings.text else { return ([], []) }
        var boxes: [SeenBox] = [], covers: Set<PictureCovered> = []
        func cover(_ places: [SeenBox], as what: PictureCovered, by share: Double) {
            let usable = places.filter(\.isUsable)
            guard !usable.isEmpty else { return }
            boxes += usable.map { $0.grown(by: share) }
            covers.insert(what)
        }
        if !leavingFaces, faces > 0 || people > 0 {
            // Someone with no face found may only be turned away, so where their head would be is covered too.
            let heads = findings.peoplePlaces.map(\.head)
                .filter { head in !findings.facePlaces.contains { head.grown(by: 0.5).holdsMiddle(of: $0) } }
            cover(findings.facePlaces, as: .face, by: 0.35)
            cover(heads, as: .face, by: 0.1)
        }
        if findings.codePlaces.count == codes.count {
            // A product's own barcode says nothing about anyone.
            cover(zip(codes, findings.codePlaces).filter { Barcode.clean($0.0) == nil }.map(\.1), as: .code, by: 0.15)
        }
        guard findings.textPlaces.count == text.count else { return (boxes, covers) }
        let lines = Array(zip(text, findings.textPlaces))
        if AskAttachments.holdsSecret(text) {
            // A card's number may be split over lines, so every line with a few digits goes, and any that is a secret by itself.
            cover(lines.filter { $0.0.filter(\.isNumber).count >= 3 || AskAttachments.holdsSecret([$0.0]) }.map(\.1), as: .secret, by: 0.15)
        }
        if use == .food {
            let seen = FoodPhotoCheck.seen(findings)
            let isScreen = !seen.isDisjoint(with: FoodPhotoCheck.screen)
            if isScreen { cover(findings.screenPlaces, as: .screen, by: 0.03) }
            // The writing on a page or a screen, wherever it is. A packet's few words stay.
            if isScreen || FoodPhotoCheck.isPage(findings) { cover(lines.map(\.1), as: .page, by: 0.15) }
        }
        return (boxes, covers)
    }

    /// Whether what is left is worth sending. Overlaps are counted once, on a coarse grid.
    public static func leavesEnough(_ boxes: [SeenBox]) -> Bool {
        let side = 40
        var covered = 0
        for row in 0..<side {
            for column in 0..<side {
                let across = (Double(column) + 0.5) / Double(side), up = (Double(row) + 0.5) / Double(side)
                if boxes.contains(where: { across >= $0.x && across <= $0.x + $0.width && up >= $0.y && up <= $0.y + $0.height }) { covered += 1 }
            }
        }
        return Double(covered) / Double(side * side) <= most
    }
}
