import CoreGraphics
import Foundation
import InglenookCore

/// Stand-ins for food photos in a UI test, which has no camera, no photo library, no model that can be
/// counted on and no network. The plate is drawn here: no real photo is in this repository (rule 7).
///
/// "-InglenookUITestMode -InglenookSeedFoodPhoto" opens the throwaway vault with Food photos on, Robin as
/// you, a made-up Claude key and Apple Health: nutrition at Read and write. With "-InglenookOpenSettings
/// foodPhotos" the sheet opens too, with the drawn plate in it. A word after the flag changes what the
/// checks say: `face` until it is cropped, `packet` for words on it, `barcode`, or `noname`, where the foods can't be named.
/// With `months` the sheet stays shut, and there are three months of invented meals to count.
enum FoodPhotoSeed {
    private static let arguments = ProcessInfo.processInfo.arguments
    static let isOn = arguments.contains("-InglenookUITestMode") && arguments.contains("-InglenookSeedFoodPhoto")
    private static var kind: String {
        guard let flag = arguments.firstIndex(of: "-InglenookSeedFoodPhoto"), flag + 1 < arguments.count else { return "" }
        return arguments[flag + 1]
    }

    static var opensSheet: Bool { isOn && kind != "months" }

    static func vault(_ fresh: Vault) -> Vault {
        var vault = fresh
        if FoodPhotos.person(in: vault.profiles) == nil {
            let robin = FamilyProfile(name: "Robin", stage: .adult, createdAt: Date())
            vault.profiles.people.append(robin)
            vault.chooseOwner(robin.id)
        }
        vault.policy.set(Grant(access: .read), for: .foodPhotos)
        vault.policy.set(Grant(access: .readWrite), for: .health)
        vault.setBrainKey("not-a-real-key", for: .claude)
        if kind == "months", let person = vault.profiles.owner { addMonths(to: &vault, for: person) }
        return vault
    }

    /// Three months of invented meals, the middle one logged for its first two weeks only. The older ones go as
    /// they would have, leaving their counts.
    private static func addMonths(to vault: inout Vault, for person: UUID) {
        let calendar = Calendar.current, now = Date()
        guard let thisMonth = calendar.dateInterval(of: .month, for: now)?.start else { return }
        for ago in 1...3 {
            guard let start = calendar.date(byAdding: .month, value: -ago, to: thisMonth) else { continue }
            for day in stride(from: 0, to: ago == 2 ? 14 : 28, by: 2) {
                guard let date = calendar.date(byAdding: .day, value: day, to: start) else { continue }
                let mark: PhotoMealMark? = day % 8 == 0 ? .takeaway : day % 6 == 0 ? .snack : nil
                vault.foodLog.keep(PhotoMeal(id: UUID(), person: person, day: MealDay.stamp(date, calendar: calendar), title: "Invented dinner", mark: mark, inHealth: false))
            }
        }
        vault.dropOldFoodPhotos(now: now, calendar: calendar)
    }

    static func findings(_ picture: CleanPicture, cropped: Bool) -> FoodPhotoFindings {
        FoodPhotoFindings(picture: picture.id, labels: ["food": 0.9, "plate": 0.8], faces: kind == "face" && !cropped ? 1 : 0, people: 0, document: 0,
                          codes: kind == "barcode" && !cropped ? ["5000157024671"] : [], text: kind == "packet" ? ["Beanco", "Baked beans"] : [])
    }

    static var foods: [PlateFood]? {
        guard kind != "noname" else { return nil }
        return [PlateFood(named: "Rice", grams: 180), PlateFood(named: "Chicken curry", grams: 250), PlateFood(named: "Peas", grams: 60)].compactMap { $0 }
    }

    /// Claude's answer, in the shape it is held to, once the guard has let the request by.
    static func answer(to request: URLRequest, networkGuard: NetworkGuard) throws -> Data {
        guard let url = request.url else { throw NetworkGuardError.noHost }
        try networkGuard.check(url)
        let foods = #"{"foods":[{"name":"Pilau rice","grams":190,"kcal":265},{"name":"Chicken tikka masala","grams":260,"kcal":410},{"name":"Garden peas","grams":55,"kcal":40}]}"#
        return try JSONSerialization.data(withJSONObject: ["stop_reason": "end_turn", "content": [["type": "text", "text": foods]]])
    }

    /// A plate with three foods on it, as a file off a camera would be.
    static var photo: Data? {
        let width = 1_200, height = 900
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        func paint(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ area: CGRect) {
            context.setFillColor(CGColor(red: red, green: green, blue: blue, alpha: 1))
            context.fillEllipse(in: area)
        }
        context.setFillColor(CGColor(red: 0.62, green: 0.47, blue: 0.34, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        paint(0.95, 0.95, 0.93, CGRect(x: 220, y: 70, width: 760, height: 760))
        paint(0.98, 0.95, 0.85, CGRect(x: 300, y: 360, width: 330, height: 330))
        paint(0.80, 0.45, 0.16, CGRect(x: 560, y: 300, width: 350, height: 350))
        for step in 0..<9 { paint(0.36, 0.62, 0.26, CGRect(x: 430 + (step % 5) * 56, y: 170 + (step / 5) * 58, width: 50, height: 50)) }
        return context.makeImage().flatMap(FoodPhotoOnDevice.jpeg)
    }
}
