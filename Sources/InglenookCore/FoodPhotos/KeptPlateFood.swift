import Foundation

/// A food Claude named in a photo of a meal, while the person was away (Michael's decision, 1 Jan 2027). Sealed until
/// Face ID, then in the vault with what else was done while they were away, for three days at most. Never the picture.
/// `PlateFood` itself stays out of any file: this is the one way a figure is held until somebody has looked.
public struct KeptPlateFood: Codable, Sendable, Equatable {
    public let name: String
    public let grams: Int?
    /// Claude's own figure, when it gave one that was inside the limits.
    public let kcalPer100g: Double?

    public init(_ food: PlateFood) {
        name = food.tidyName
        grams = food.grams
        kcalPer100g = food.givenPer100g
    }

    /// Read back by the same rules as Claude's reply, so a figure outside the limits is dropped, and a name that isn't a
    /// food's is no food at all.
    public var food: PlateFood? {
        let grams = grams.map(Double.init)
        return PlateFood(named: name, grams: grams, kcal: grams.flatMap { grams in kcalPer100g.map { $0 * grams / 100 } })
    }

    public static func foods(_ kept: [KeptPlateFood]) -> [PlateFood] { Array(kept.compactMap(\.food).prefix(PlateFood.maxFoods)) }
}

extension FoodPhotos {
    /// "From your photo on Friday at 12:40. Check it before you save it."
    public static func awayLine(eaten: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEEE"
        return "From your photo on \(formatter.string(from: eaten)) at \(BriefingBuilder.time(eaten, calendar)). Check it before you save it."
    }
}

extension KeptAway {
    /// Foods from a photo are for the one adult who took it, and only while their health numbers are in sight.
    /// - Parameter person: whose meals can be photographed on this device now.
    mutating func followFoodPhotos(of person: FamilyProfile.ID?, numbersHidden: Bool) {
        drop { result in
            guard result.kind == .food else { return false }
            if numbersHidden || person == nil { return true }
            guard case .plate(_, _, let owner)? = result.finding else { return false }
            return owner != person
        }
    }
}
