import InglenookCore
import SwiftUI

// The sheet a child picks a sticker from, after a grown-up ticks their chore. Big pictures, their
// favourites first, one tap to choose, and nothing they need to read. Not now is always there, and the
// star is theirs either way.

extension View {
    /// Once, at the root: opens the sheet over whatever screen the chore was ticked on. It is inside the
    /// lock, so it never opens from the lock screen, and goes when Inglenook locks.
    func asksForStickers() -> some View { modifier(AsksForStickers()) }
}

private struct AsksForStickers: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        @Bindable var desk = model.stickerDesk
        content.sheet(item: $desk.round, onDismiss: { model.stickersChosen() }) { round in
            StickerSheet(asks: round.asks)
        }
    }
}

struct StickerSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let asks: [StickerDesk.Ask]
    @State private var index = 0
    /// The one just tapped, shown large for a moment.
    @State private var picked: String?

    private var ask: StickerDesk.Ask? { asks.indices.contains(index) ? asks[index] : nil }

    var body: some View {
        NavigationStack {
            Group {
                if let ask {
                    ZStack {
                        choices(for: ask)
                            .opacity(picked == nil ? 1 : 0)
                            .allowsHitTesting(picked == nil)
                            .accessibilityHidden(picked != nil)
                        if let picked {
                            StickerChosen(sticker: picked, person: ask.person)
                                .transition(.scale(scale: 0.6).combined(with: .opacity))
                        }
                    }
                }
            }
            .background(Brand.page)
            .navigationTitle(ask.map { "\(Possessive.of($0.person)) sticker" } ?? "Sticker")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Not now") { model.stickerDesk.notNow() }
                }
            }
        }
        .sensoryFeedback(trigger: picked) { _, new in new == nil ? nil : .success }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 620)
        #endif
    }

    private func choices(for ask: StickerDesk.Ask) -> some View {
        let stickers = model.vault.stickers
        let favourites = stickers.favourites(of: ask.person, pack: StickerArt.pack)
        return ScrollView {
            LazyVStack(spacing: 8) {
                Text(ask.title)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    // The dots are said with the title: on their own they were an element too small to touch.
                    .accessibilityLabel(asks.count > 1 ? "\(ask.title), chore \(index + 1) of \(asks.count)" : ask.title)
                if asks.count > 1 { StickerDots(count: asks.count, at: index) }
                if !favourites.isEmpty { group("Favourites", favourites, for: ask) }
                if !stickers.drawn.isEmpty { group("Drawn for you", stickers.drawn.reversed().map(\.name), for: ask) }
                ForEach(StickerArt.pack.groups) { group($0.name, $0.stickers, for: ask) }
                FooterText("Not now puts this off for five minutes. The star is \(ask.person)'s either way, and a sticker can be chosen later on their own screen.")
                    .font(.footnote)
                    .padding(.vertical, 16)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        // A new chore starts at the top, where the favourites are.
        .id(ask.id)
    }

    private func group(_ title: String, _ stickers: [String], for ask: StickerDesk.Ask) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Brand.inkMuted)
                .padding(.top, 12)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 12)], spacing: 12) {
                ForEach(stickers, id: \.self) { sticker in
                    Button { choose(sticker, for: ask) } label: {
                        StickerPicture(name: sticker)
                            .padding(4)
                            .frame(maxWidth: .infinity)
                            .contentShape(.rect)
                    }
                    .buttonStyle(StickerPress())
                    .accessibilityLabel(model.vault.stickers.spoken(sticker, pack: StickerArt.pack) ?? "Sticker")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func choose(_ sticker: String, for ask: StickerDesk.Ask) {
        guard picked == nil else { return }
        model.chooseSticker(sticker, for: ask)
        withAnimation(reduceMotion ? nil : .bouncy) { picked = sticker }
        let earned = model.vault.stickers.path(for: ask.person, stars: model.vault.stars)?.isEarned == true
        Task {
            try? await Task.sleep(for: .seconds(earned ? 2.4 : 1.2))
            if index + 1 < asks.count {
                index += 1
                withAnimation(reduceMotion ? nil : .default) { picked = nil }
            } else if model.stickerDesk.round?.asks == asks {
                model.stickerDesk.round = nil
            }
        }
    }
}

/// Pressed in a little, as a real sticker is.
private struct StickerPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.9 : 1)
    }
}

/// How many chores are waiting for a sticker, as dots, so a child sees it without reading.
private struct StickerDots: View {
    let count: Int
    let at: Int

    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<count, id: \.self) { place in
                Circle()
                    .fill(place <= at ? Color.accentColor : Brand.tileWash)
                    .frame(width: 12, height: 12)
            }
        }
        // Said with the chore's title above them.
        .accessibilityHidden(true)
    }
}

/// The sticker just chosen, large, over the path it is now on.
private struct StickerChosen: View {
    @Environment(AppModel.self) private var model
    let sticker: String
    let person: String

    var body: some View {
        let path = model.vault.stickers.path(for: person, stars: model.vault.stars)
        ScrollView {
            VStack(spacing: 24) {
                StickerPicture(name: sticker)
                    .frame(width: 220, height: 220)
                if let path { StickerPathView(path: path) }
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            let name = model.vault.stickers.spoken(sticker, pack: StickerArt.pack) ?? "Sticker"
            AccessibilityNotification.Announcement([name, path?.line].compactMap { $0 }.joined(separator: ". ")).post()
        }
    }
}

/// The stickers on the way to a reward: a spot for each one it takes, filled in order, then the reward.
struct StickerPathView: View {
    let path: StickerPath
    @ScaledMetric(relativeTo: .title3) private var spot: CGFloat = 52

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(path.line)
                .font(.title3)
                .fixedSize(horizontal: false, vertical: true)
            // Grows with the text, up to a point: ten spots still fit a phone's width in a few rows.
            let side = min(spot, 76)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: side), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(0..<path.needed, id: \.self) { place in
                    ZStack {
                        Circle().fill(Brand.tileWash)
                        if path.steps.indices.contains(place) { StickerPicture(name: path.steps[place].sticker) }
                    }
                    .frame(width: side, height: side)
                }
                Image(systemName: path.isEarned ? "gift.fill" : "gift")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: side, height: side)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(path.line)
    }
}
