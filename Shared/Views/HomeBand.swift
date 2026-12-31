import InglenookCore
import SwiftUI

// The moment at the top of Home (Michael, 30 Dec 2026): the date, the one sentence that matters next, a line of weather,
// and a small house on a hill in the morning, the day, the evening or the night. Flat, in the brand's own colours, with
// no gradient. Nothing in it moves, so it is the same with Reduce Motion on.

/// The colours of the picture, for one part of the day in light or dark. Every one is from the brand's own families.
struct HomeSky {
    let sky, orb, far, near, wall, roof, door: Color
    /// Light words go on it.
    let isDark: Bool

    init(_ scene: HomeScene, darkMode: Bool) {
        isDark = darkMode || scene.isDark
        wall = Self.rgb(0xF4F2ED)
        roof = Self.rgb(isDark ? 0x06282B : 0x0E5A61)
        switch scene {
        case .morning, .day:
            sky = Self.rgb(darkMode ? 0x143A3D : scene == .morning ? 0xCFE6E4 : 0xD8EAE8)
            orb = scene == .morning ? Self.rgb(darkMode ? 0xFF8656 : 0xFFB38F) : Self.rgb(0xE0B43C)
            far = Self.rgb(darkMode ? 0x1D4A4C : 0x9CCBC7)
            near = Self.rgb(darkMode ? 0x0E5A61 : 0x6FAFAB)
            door = Self.rgb(darkMode ? 0xFF8656 : 0xC9481C)
        case .evening:
            sky = Self.rgb(0x0B2A2E)
            orb = Self.rgb(0xF4F2ED)
            far = Self.rgb(0x123D42)
            near = Self.rgb(0x0E5A61)
            // Someone is in.
            door = Self.rgb(0xFF8656)
        case .night:
            sky = Self.rgb(0x06282B)
            orb = Self.rgb(0xF4F2ED)
            far = Self.rgb(0x0E3438)
            near = Self.rgb(0x143A3D)
            door = Self.rgb(0x123D42)
        }
    }

    private static func rgb(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

struct HomeBand: View {
    @Environment(\.colorScheme) private var colorScheme
    let scene: HomeScene
    let headline: HomeHeadline
    /// The weather, or how tomorrow starts.
    let line: String?
    /// The date, at the largest text, where the header has no room for it.
    let date: String?
    /// As wide as what is under it.
    let width: CGFloat
    /// Opens what the sentence is about. Nil when it is about nothing in particular.
    let open: (() -> Void)?

    var body: some View {
        let sky = HomeSky(scene, darkMode: colorScheme == .dark)
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if let open {
                    Button(action: open) { words }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens it")
                } else {
                    words
                }
            }
            .accessibilityIdentifier("home-headline")
            .frame(maxWidth: width, alignment: .leading)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity)
            HomeScenery(scene: scene, sky: sky)
        }
        .padding(.top, 10)
        // The sky goes on above it, for a pull down.
        .background { sky.sky.padding(.top, -1_200) }
        .environment(\.colorScheme, sky.isDark ? .dark : .light)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let date { Text(date).font(.subheadline.weight(.semibold)) }
            Text(headline.title)
                .font(BrandLook.shared.display(.largeTitle, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            if let line { Text(line).font(.body) }
        }
        .foregroundStyle(Color.primary)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Two hills, the sun or the moon, and the small house. The hills are as wide as the screen, and the rest keeps its size.
private struct HomeScenery: View {
    let scene: HomeScene
    let sky: HomeSky

    /// Across the screen, down, and how big.
    private var orb: (x: CGFloat, y: CGFloat, radius: CGFloat) {
        switch scene {
        case .morning: (0.815, 30, 30)
        case .day: (0.5, 22, 20)
        case .evening: (0.18, 18, 15)
        case .night: (0.4, 16, 13)
        }
    }

    private var stars: [(x: CGFloat, y: CGFloat)] {
        switch scene {
        case .morning, .day: []
        case .evening: [(0.385, 22), (0.55, 8), (0.87, 14)]
        case .night: [(0.08, 26), (0.22, 8), (0.55, 24), (0.67, 6), (0.87, 14), (0.95, 32)]
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .topLeading) {
                ForEach(Array(stars.enumerated()), id: \.offset) { _, star in
                    Circle().fill(sky.orb).frame(width: 3, height: 3).position(x: star.x * width, y: star.y)
                }
                Circle().fill(sky.orb)
                    .frame(width: orb.radius * 2, height: orb.radius * 2)
                    .position(x: orb.x * width, y: orb.y)
                HomeHill(isNear: false).fill(sky.far)
                HomeHill(isNear: true).fill(sky.near)
                ZStack {
                    HomeHouse(part: .wall).fill(sky.wall)
                    HomeHouse(part: .roof).fill(sky.roof)
                    HomeHouse(part: .door).fill(sky.door)
                }
                .frame(width: 48, height: 40)
                .position(x: 0.72 * width, y: 60)
            }
        }
        .frame(height: 106)
        .accessibilityHidden(true)
    }
}

/// Drawn on a screen 390 points wide, and stretched across a wider one.
private struct HomeHill: Shape {
    let isNear: Bool

    func path(in rect: CGRect) -> Path {
        let scale = rect.width / 390
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * scale, y: y) }
        return Path { path in
            if isNear {
                path.move(to: at(0, 82))
                path.addCurve(to: at(240, 78), control1: at(80, 62), control2: at(170, 76))
                path.addCurve(to: at(390, 74), control1: at(300, 80), control2: at(350, 70))
            } else {
                path.move(to: at(0, 58))
                path.addCurve(to: at(196, 52), control1: at(70, 30), control2: at(130, 44))
                path.addCurve(to: at(390, 48), control1: at(262, 60), control2: at(320, 32))
            }
            path.addLine(to: CGPoint(x: rect.width, y: rect.height))
            path.addLine(to: CGPoint(x: 0, y: rect.height))
            path.closeSubpath()
        }
    }
}

/// The house, in a box 48 by 40.
private struct HomeHouse: Shape {
    enum Part { case wall, roof, door }
    let part: Part

    func path(in rect: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x, y: rect.minY + y) }
        return Path { path in
            switch part {
            case .wall: path.addLines([at(5, 40), at(5, 18), at(24, 3), at(43, 18), at(43, 40)])
            case .roof: path.addLines([at(0, 20), at(24, 0), at(48, 20), at(43, 23), at(24, 7), at(5, 23)])
            case .door:
                path.move(to: at(19, 40))
                path.addLine(to: at(19, 29))
                path.addCurve(to: at(29, 29), control1: at(19, 22.4), control2: at(29, 22.4))
                path.addLine(to: at(29, 40))
            }
            path.closeSubpath()
        }
    }
}

/// Your face, at the top right of Home: the way to what only changes things for you. A circle, whatever the letter, so it
/// is drawn here and not by the bar, which stretches round a letter.
struct HomeFace: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openYou) private var openYou
    #if os(macOS)
    private static let size: CGFloat = 28
    #else
    private static let size: CGFloat = 44
    #endif

    var body: some View {
        let name = model.homeOwner?.name
        Button { openYou() } label: {
            Group {
                if let initial = EventRowStyle.initial(for: name) {
                    Text(initial).lineLimit(1).minimumScaleFactor(0.5)
                } else {
                    Image(systemName: "person.fill")
                }
            }
            .font(.headline)
            .foregroundStyle(Color.primary)
            .frame(width: Self.size, height: Self.size)
            .background(Surface.card, in: .circle)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name.map { "\($0), your settings" } ?? "Your settings")
        .accessibilityIdentifier("home-face")
    }
}
