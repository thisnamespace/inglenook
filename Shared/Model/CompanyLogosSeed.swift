#if DEBUG
import CoreGraphics
import Foundation
import InglenookCore

/// "-InglenookSeedLogos" beside "-InglenookSeedBoard": Company logos on with an invented key, most of the list got. Beside
/// "-InglenookSeedSpent" too, two invented places have a picture: a drawing looked up for one, and a symbol chosen for
/// the other. No company's logo is ever in a seed: what shows is drawn here. Only in the throwaway vault a UI test runs
/// with (rule 7).
enum CompanyLogosSeed {
    static let isOn = BoardSeed.isOn && ProcessInfo.processInfo.arguments.contains("-InglenookSeedLogos")

    static func vault(_ fresh: Vault, now: Date = Date()) -> Vault {
        var vault = fresh
        vault.policy.set(Grant(access: .read), for: .companyLogos)
        var state = CompanyLogosState()
        state.apiKey = "seed"
        state.count = 214
        state.left = 12
        state.lastAsked = now
        vault.companyLogos = state
        return vault
    }

    static func add(to store: inout MoneyStore) {
        if let drawing { store.setLook(PlaceLook(logo: drawing), for: PaymentKey.payee("Harbour cinema")) }
        store.setLook(PlaceLook(symbol: "cup.and.saucer.fill", colour: .rust), for: PaymentKey.payee("Coffee cart"))
    }

    /// A white square with a pale ring, so the edge round a white logo can be seen to be needed.
    static let drawing: Data? = {
        guard let context = CGContext(data: nil, width: 128, height: 128, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
        context.setStrokeColor(CGColor(red: 0.2, green: 0.45, blue: 0.5, alpha: 1))
        context.setLineWidth(12)
        context.strokeEllipse(in: CGRect(x: 34, y: 34, width: 60, height: 60))
        return context.makeImage().flatMap { PictureSizing.jpeg(of: $0, longestSide: 128) }
    }()
}
#endif
