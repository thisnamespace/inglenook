import InglenookCore
import SwiftUI

/// A small square to tell a place, a payment, a bill, an account or a kind of spending by (Michael, 30 Dec 2026): the
/// picture chosen for it, or its company's logo, or a tile made here, which is always there. VoiceOver skips it: the
/// name is always beside it.
struct PlaceMark: View {
    @Environment(AppModel.self) private var model
    let face: PlaceFace
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 32

    init(_ face: PlaceFace) { self.face = face }

    var body: some View {
        // Stops growing at 44 points, as a Settings row's square does, so the words keep the room.
        let side = min(side, 44)
        let look = face.key.flatMap { model.placeLooks?.byPlace[$0] }
        Group {
            if let picture = picture(look) {
                LogoSquare(image: picture, side: side)
            } else {
                TileSquare(tile: look?.tile ?? face.tile, side: side)
            }
        }
        .accessibilityHidden(true)
        .task {
            await model.openCompanyLogos()
            await model.openHomeLogos()
        }
    }

    /// The first there is (`PlaceFace.sources`): the person's own, the one that came with the app, one from the family's own home, then one got by
    /// Company logos.
    private func picture(_ look: PlaceLook?) -> CGImage? {
        for source in face.sources(look: look, bundled: BundledLogoShelf.shared.ids, home: model.vault.homeLogosOn, downloads: model.vault.companyLogosOn) {
            let image = switch source {
            case .chosen(let picture): model.companyLogoShelf.image(from: picture)
            case .bundled(let id): BundledLogoShelf.shared.image(for: id)
            case .fromHome(let id): model.homeLogoShelf.image(for: id)
            case .downloaded(let id): model.companyLogoShelf.image(for: id)
            }
            if let image { return image }
        }
        return nil
    }
}

/// A logo, whole and on white, as a company draws it to be seen, in light and dark alike. Or a photo, already square.
struct LogoSquare: View {
    let image: CGImage
    let side: CGFloat

    var body: some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .scaledToFit()
            .frame(width: side, height: side)
            .background(Color.white)
            .modifier(MarkEdge(side: side))
    }
}

/// A symbol or a name's first letters, in white on a colour that white reads on (`TileColour`).
struct TileSquare: View {
    let tile: PlaceTile
    let side: CGFloat

    var body: some View {
        sign
            .foregroundStyle(Color.white)
            .frame(width: side, height: side)
            .background(Color(tile: tile.colour))
            .modifier(MarkEdge(side: side))
    }

    @ViewBuilder private var sign: some View {
        switch tile.sign {
        case .symbol(let name): Image(systemName: name).font(.system(size: side * 0.46, weight: .semibold))
        case .letters(let letters): Text(letters).font(.system(size: side * 0.42, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

/// Rounded, with a hairline round it, so a white logo shows on a white row and a dark tile on a dark one.
private struct MarkEdge: ViewModifier {
    let side: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: side * 0.24)
        content
            .clipShape(shape)
            .overlay { shape.strokeBorder(Color.primary.opacity(0.22), lineWidth: 0.5) }
    }
}

extension Color {
    init(tile: TileColour) {
        let colour = tile.colour
        self.init(red: Double(colour.red) / 255, green: Double(colour.green) / 255, blue: Double(colour.blue) / 255)
    }
}

/// A row with its mark in front.
struct Marked<Content: View>: View {
    let face: PlaceFace
    let content: Content

    init(_ face: PlaceFace, @ViewBuilder content: () -> Content) {
        self.face = face
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            PlaceMark(face)
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
