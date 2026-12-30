#if DEBUG
import CoreGraphics
import Foundation
import InglenookCore

/// Stand-ins for a pinned picture in a UI test, which has no camera and no photo library. The flyer and the drawing are drawn
/// here: no real picture is in this repository (rule 7). Debug builds only.
///
/// "-InglenookSeedPin" beside "-InglenookSeedHomeControl" (`HomeLinkSeed`) opens the pin sheet with a drawn flyer, on
/// "-InglenookOpenSettings homepins". With `warns` after the flag there is everything to point out, and with `plain` there is
/// no date on it. Without the flag that screen shows what is up: one drawing, or nothing with "-InglenookSeedHomeBare".
@MainActor
enum HomePinSeed {
    private static let arguments = ProcessInfo.processInfo.arguments
    static let isOn = HomeLinkSeed.controls
    static let opensSheet = isOn && arguments.contains("-InglenookSeedPin")
    private static var taken = false

    private static var kind: String {
        guard let flag = arguments.firstIndex(of: "-InglenookSeedPin"), flag + 1 < arguments.count else { return "" }
        return arguments[flag + 1]
    }

    /// The flyer, once: closing its sheet leaves it closed.
    static func takePhoto() -> Data? {
        guard !taken else { return nil }
        taken = true
        return flyer
    }

    static func findings(_ picture: HomePinPicture) -> HomePinFindings {
        switch kind {
        case "warns":
            return HomePinFindings(picture: picture.id, faces: 2, codes: ["WIFI:S:Seaview;T:WPA;P:teapot;;"],
                                   text: "Party at 12 Acacia Avenue\nRing Gran on 07700 900123\nWe're away from Friday")
        case "plain":
            return HomePinFindings(picture: picture.id, faces: 0, codes: [], text: "")
        default:
            return HomePinFindings(picture: picture.id, faces: 0, codes: [], text: "Swimming gala\n\(day(15)), 10am to 12 noon\nReturn the slip by \(day(9))")
        }
    }

    private static func day(_ ahead: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEEE d MMMM yyyy"
        return formatter.string(from: Calendar.current.date(byAdding: .day, value: ahead, to: Date()) ?? Date())
    }

    /// What is up in the pretend home: a drawing on the kitchen's screen, or nothing.
    static func pins(isBare: Bool) -> PretendPins {
        var pins = PretendPins()
        pins.screens = [HomePinScreen(id: "kitchen", name: "Kitchen screen"), HomePinScreen(id: "hall", name: "Hall screen")]
        if !isBare, let drawing {
            pins.up = [PretendPins.Pin(id: "pin-seeded", title: "Percy's rocket", until: nil, screens: ["kitchen"], jpeg: drawing)]
        }
        return pins
    }

    // MARK: Drawn here

    /// A flyer: a coloured band, a title and some lines, a little crooked on a table.
    private static var flyer: Data? {
        draw(width: 1_500, height: 1_800) { context in
            context.setFillColor(CGColor(red: 0.62, green: 0.47, blue: 0.34, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 1_500, height: 1_800))
            context.translateBy(x: 750, y: 900)
            context.rotate(by: 0.06)
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: -560, y: -760, width: 1_120, height: 1_520))
            context.setFillColor(CGColor(red: 0.16, green: 0.45, blue: 0.62, alpha: 1))
            context.fill(CGRect(x: -560, y: 460, width: 1_120, height: 300))
            context.setFillColor(CGColor(red: 0.2, green: 0.2, blue: 0.2, alpha: 1))
            for line in 0..<8 { context.fill(CGRect(x: -440, y: 300 - line * 110, width: line % 3 == 2 ? 520 : 860, height: 34)) }
        }
    }

    /// A child's rocket: a triangle on a box, on white.
    private static var drawing: Data? {
        draw(width: 600, height: 600) { context in
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 600, height: 600))
            context.setFillColor(CGColor(red: 0.85, green: 0.3, blue: 0.25, alpha: 1))
            context.fill(CGRect(x: 230, y: 140, width: 140, height: 240))
            context.setFillColor(CGColor(red: 0.95, green: 0.7, blue: 0.2, alpha: 1))
            context.addLines(between: [CGPoint(x: 230, y: 380), CGPoint(x: 370, y: 380), CGPoint(x: 300, y: 500)])
            context.fillPath()
        }
    }

    private static func draw(width: Int, height: Int, _ painting: (CGContext) -> Void) -> Data? {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        painting(context)
        return context.makeImage().flatMap { HomePinOnDevice.jpeg($0, quality: 0.8) }
    }
}
#endif
