import CoreGraphics
import Foundation
import InglenookCore

/// The logos this build came with (`BundledLogos`), read from the app and nowhere else.
@MainActor
final class BundledLogoShelf {
    static let shared = BundledLogoShelf()

    /// Whose are here.
    private(set) var ids: Set<String>
    /// Whether this build came with any. Then Company logos has nothing to offer.
    let isInBuild: Bool
    private let folder: URL?
    /// Each drawn once. Cleared as Inglenook locks: which ones were drawn says which places were on screen.
    private var drawn: [String: CGImage] = [:]

    private init() {
        let inApp = Bundle.main.url(forResource: BundledLogos.folder, withExtension: nil)
        let there = BundledLogos.ids(among: inApp.flatMap { try? FileManager.default.contentsOfDirectory(atPath: $0.path) } ?? [])
        #if DEBUG
        // A test sees the same on every Mac, whatever its folder holds. Only the screen that shows the set has the real one.
        let isHidden = BoardSeed.isOn && SettingsScreen.asked != .bundledLogos
        let ids = BundledLogosSeed.isOn ? BundledLogosSeed.ids : isHidden ? [] : there
        #else
        let ids = there
        #endif
        folder = inApp
        self.ids = ids
        isInBuild = !ids.isEmpty
    }

    func image(for id: String) -> CGImage? {
        guard ids.contains(id) else { return nil }
        if let image = drawn[id] { return image }
        guard let image = read(id) else {
            // One that can't be drawn isn't tried again.
            ids.remove(id)
            return nil
        }
        drawn[id] = image
        return image
    }

    private func read(_ id: String) -> CGImage? {
        #if DEBUG
        if BundledLogosSeed.isOn { return BundledLogosSeed.drawing(id) }
        #endif
        guard let folder, let file = BundledLogos.file(for: id), let data = try? Data(contentsOf: folder.appendingPathComponent(file)) else { return nil }
        return PictureSizing.image(from: data, longestSide: CompanyLogos.side)
    }

    func clear() { drawn = [:] }
}

#if DEBUG
/// "-InglenookSeedBundledLogos" with "-InglenookUITestMode": as if the build came with logos, but for the last few of the
/// list. No company's logo is in it: each is a plain shape drawn here, dark on nothing, so a light square has to be
/// behind it to be seen in the dark (rule 7).
enum BundledLogosSeed {
    static let isOn = BoardSeed.isOn && ProcessInfo.processInfo.arguments.contains("-InglenookSeedBundledLogos")
    static let ids = Set(KnownPlaces.all.dropLast(12).map(\.id))

    static func drawing(_ id: String) -> CGImage? {
        guard let context = CGContext(data: nil, width: 128, height: 128, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let shape = CGRect(x: 28, y: 28, width: 72, height: 72)
        context.setFillColor(CGColor(red: 0.08, green: 0.12, blue: 0.2, alpha: 1))
        if id.utf8.count.isMultiple(of: 2) { context.fillEllipse(in: shape) } else { context.fill(shape) }
        return context.makeImage()
    }
}
#endif
