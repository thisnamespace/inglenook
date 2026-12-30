import InglenookCore
import SwiftUI

/// A preview of a child's frame, drawn on this device: their name, today's chores with a sticker on each
/// done one, and the path to their reward, over the theme they chose. A picture 800 by 480, in the six inks
/// of an e-paper screen, scaled to fit, so its words are part of it and don't follow the text size.
/// VoiceOver hears what is on it. Nothing is sent to a frame.
struct ChildFrameView: View {
    @Environment(AppModel.self) private var model
    let frame: ChildFrame
    private static let size = CGSize(width: ChildFrame.width, height: ChildFrame.height)

    var body: some View {
        GeometryReader { proxy in
            let scale = proxy.size.width / Self.size.width
            ZStack(alignment: .topLeading) {
                FrameScene(theme: frame.theme)
                words
            }
            .frame(width: Self.size.width, height: Self.size.height)
            .scaleEffect(scale, anchor: .topLeading)
        }
        .aspectRatio(Self.size, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Brand.inkMuted.opacity(0.4)) }
        .dynamicTypeSize(.large)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(spoken)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(frame.name)
                .font(.system(size: 54, weight: .heavy, design: .rounded))
                .foregroundStyle(frame.theme == .meadow ? Color.black : .white)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                // The top right is the frame's own, for its lights.
                .frame(width: 540, height: 70, alignment: .leading)
            HStack(alignment: .top, spacing: 16) {
                ForEach(frame.chores) { card($0) }
            }
            .padding(.top, 8)
            Spacer(minLength: 0)
            if let path = frame.path { spots(path) }
        }
        .padding(24)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
    }

    private func card(_ chore: ChildFrame.Chore) -> some View {
        VStack(spacing: 6) {
            Group {
                if let sticker = chore.sticker {
                    StickerPicture(name: sticker)
                } else if chore.isDone {
                    // Done, and its sticker not chosen yet.
                    Image(systemName: "star.fill").font(.system(size: 72)).foregroundStyle(Ink.yellow)
                } else {
                    Circle().strokeBorder(.black, style: StrokeStyle(lineWidth: 3, dash: [8, 8])).frame(width: 84, height: 84)
                }
            }
            .frame(width: 104, height: 104)
            Text(chore.title)
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .foregroundStyle(.black)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .frame(height: 62)
        }
        .padding(8)
        .frame(width: 176)
        .background(.white, in: .rect(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.black, lineWidth: 4) }
    }

    private func spots(_ path: StickerPath) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                ForEach(0..<path.needed, id: \.self) { place in
                    ZStack {
                        Circle().fill(.white)
                        Circle().strokeBorder(.black, lineWidth: 3)
                        if path.steps.indices.contains(place) { StickerPicture(name: path.steps[place].sticker) }
                    }
                    .frame(width: 62, height: 62)
                }
                Image(systemName: "gift.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(Ink.red)
                    .frame(width: 62, height: 62)
            }
            Text(path.isEarned ? "\(path.reward) is ready!" : path.reward)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundStyle(.black)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }

    /// "Percy's frame, Space. Brush teeth, done, unicorn. Make the bed. 4 of 10 stickers for Cinema trip."
    private var spoken: String {
        var lines = ["\(Possessive.of(frame.name)) frame, \(frame.theme.label)"]
        for chore in frame.chores {
            var words = chore.title
            if chore.isDone { words += ", done" }
            if let sticker = chore.sticker, let name = model.vault.stickers.spoken(sticker, pack: StickerArt.pack) { words += ", \(name)" }
            lines.append(words)
        }
        if let path = frame.path { lines.append(path.line) }
        return lines.joined(separator: ". ")
    }
}

/// The inks an e-paper frame has.
private enum Ink {
    static let red = Color(.sRGB, red: 1, green: 0, blue: 0)
    static let yellow = Color(.sRGB, red: 1, green: 1, blue: 0)
    static let green = Color(.sRGB, red: 0, green: 1, blue: 0)
    static let blue = Color(.sRGB, red: 0, green: 0, blue: 1)
}

/// The picture behind a frame: space, a meadow or the sea, on an 800 by 480 square, whatever size it is shown.
struct FrameScene: View {
    let theme: StickerTheme

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / CGFloat(ChildFrame.width), y: size.height / CGFloat(ChildFrame.height))
            switch theme {
            case .space: Self.space(&context)
            case .meadow: Self.meadow(&context)
            case .sea: Self.sea(&context)
            }
        }
        .accessibilityHidden(true)
    }

    private static let whole = CGRect(x: 0, y: 0, width: ChildFrame.width, height: ChildFrame.height)

    /// The ground along the foot, with a black line on top.
    private static func ground(_ context: inout GraphicsContext, from left: Double, by first: Double, to middle: Double, by second: Double,
                               right: Double, ink: Color) {
        var top = Path()
        top.move(to: CGPoint(x: 0, y: left))
        top.addCurve(to: CGPoint(x: 420, y: middle), control1: CGPoint(x: 130, y: first), control2: CGPoint(x: 280, y: first))
        top.addCurve(to: CGPoint(x: 800, y: right), control1: CGPoint(x: 540, y: second), control2: CGPoint(x: 680, y: second))
        var fill = top
        fill.addLine(to: CGPoint(x: 800, y: 480))
        fill.addLine(to: CGPoint(x: 0, y: 480))
        fill.closeSubpath()
        context.fill(fill, with: .color(ink))
        context.stroke(top, with: .color(.black), lineWidth: 5)
    }

    private static func ring(_ context: inout GraphicsContext, _ x: Double, _ y: Double, _ across: Double, _ down: Double, ink: Color, line: Double) {
        context.stroke(Path(ellipseIn: CGRect(x: x - across, y: y - down, width: across * 2, height: down * 2)), with: .color(ink), lineWidth: line)
    }

    private static func space(_ context: inout GraphicsContext) {
        context.fill(Path(whole), with: .color(Ink.blue))
        let stars: [(Double, Double, Double)] = [
            (67, 90, 4), (145, 74, 2), (190, 103, 4), (211, 134, 2), (57, 166, 5), (180, 222, 4), (223, 248, 5), (33, 257, 4), (265, 100, 2),
            (318, 75, 5), (377, 88, 4), (296, 167, 4), (358, 215, 5), (327, 255, 4), (434, 158, 2), (483, 250, 5), (568, 121, 4), (502, 315, 5),
            (647, 204, 5), (717, 174, 4), (758, 184, 4), (704, 247, 2), (625, 281, 2), (712, 236, 4),
        ]
        for (x, y, side) in stars {
            context.fill(Path(ellipseIn: CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side)), with: .color(.white))
        }
        ground(&context, from: 377, by: 325, to: 352, by: 372, right: 340, ink: .white)
        for (x, y, across) in [(26.0, 418.0, 14.0), (752, 404, 11), (702, 452, 16)] {
            ring(&context, x, y, across, across * 0.4, ink: .black, line: 4)
        }
    }

    private static func meadow(_ context: inout GraphicsContext) {
        context.fill(Path(whole), with: .color(.white))
        for (radius, ink) in [(222.0, Ink.red), (199, Ink.yellow), (177, Ink.green), (154, Ink.blue)] {
            ring(&context, 685, 330, radius, radius, ink: ink, line: 22)
        }
        for radius in [233.0, 210, 188, 165, 143] { ring(&context, 685, 330, radius, radius, ink: .black, line: 3) }
        ground(&context, from: 373, by: 320, to: 352, by: 372, right: 328, ink: Ink.green)
        for (x, y) in [(26.0, 430.0), (776, 372), (740, 440)] {
            for petal in 0..<5 {
                let turn = Double(petal) * 2 * .pi / 5
                let left = x + cos(turn) * 7 - 5
                let top = y + sin(turn) * 7 - 5
                let one = Path(ellipseIn: CGRect(x: left, y: top, width: 10, height: 10))
                context.fill(one, with: .color(.white))
                context.stroke(one, with: .color(.black), lineWidth: 1.5)
            }
            context.fill(Path(ellipseIn: CGRect(x: x - 4, y: y - 4, width: 8, height: 8)), with: .color(Ink.yellow))
        }
    }

    private static func sea(_ context: inout GraphicsContext) {
        context.fill(Path(whole), with: .color(Ink.blue))
        for (x, y, radius) in [(60.0, 118.0, 6.0), (72, 98, 4), (330, 92, 5), (560, 110, 6), (574, 90, 4), (150, 334, 7), (166, 312, 5), (470, 334, 6)] {
            ring(&context, x, y, radius, radius, ink: .white, line: 3)
        }
        for (x, foot, height) in [(18.0, 380.0, 140.0), (44, 372, 88), (764, 356, 84), (788, 360, 140)] {
            var weed = Path()
            weed.move(to: CGPoint(x: x, y: foot))
            let lower = CGPoint(x: x + 18, y: foot - height * 0.4)
            let upper = CGPoint(x: x - 18, y: foot - height * 0.6)
            weed.addCurve(to: CGPoint(x: x, y: foot - height), control1: lower, control2: upper)
            context.stroke(weed, with: .color(.black), style: StrokeStyle(lineWidth: 14, lineCap: .round))
            context.stroke(weed, with: .color(Ink.green), style: StrokeStyle(lineWidth: 8, lineCap: .round))
        }
        ground(&context, from: 382, by: 345, to: 374, by: 336, right: 362, ink: Ink.yellow)
    }
}
