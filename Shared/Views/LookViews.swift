import InglenookCore
import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

// Looks (design pass group 7): Standard, Warm and Future. Standard sets no colour at all, so the
// system draws every page. The others set a page colour behind every Form and List through one
// modifier, `lookPage()`, and their card colour behind every Section's rows through another,
// `lookRows()`. `LookTests` finds any Form or List without the first and any Section without the
// second.

extension Color {
    /// A look's colour, light or dark with the system's appearance.
    init(look pair: LookPair) {
        #if os(iOS)
        self.init(uiColor: UIColor { traits in
            let colour = pair.colour(dark: traits.userInterfaceStyle == .dark)
            return UIColor(red: CGFloat(colour.red) / 255, green: CGFloat(colour.green) / 255,
                           blue: CGFloat(colour.blue) / 255, alpha: 1)
        })
        #else
        self.init(nsColor: NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let colour = pair.colour(dark: dark)
            return NSColor(srgbRed: CGFloat(colour.red) / 255, green: CGFloat(colour.green) / 255,
                           blue: CGFloat(colour.blue) / 255, alpha: 1)
        })
        #endif
    }
}

extension BrandLook {
    /// Sets the colours and titles of a look. Standard clears them all, so nothing is overridden.
    func apply(_ look: Look) {
        let colours = look.colours
        page = look.setsColours ? Color(look: colours.page) : nil
        card = look.setsColours ? Color(look: colours.card) : nil
        accent = look.setsAccent ? Color(look: colours.accent) : nil
        accentInk = look.setsAccent ? Color(look: colours.accentInk) : nil
        onAccent = look.setsAccent ? Color(look: colours.onAccent) : nil
        accentWash = look.setsAccent ? Color(look: colours.accentWash) : nil
        expandedTitles = look.displayTitles == .expanded
    }
}

/// The page behind a Form or List. With Standard it sets nothing; with another look it hides the
/// system's page and puts the look's behind it. Rows take the look's card through `lookRows()`.
private struct LookPage: ViewModifier {
    func body(content: Content) -> some View {
        let setsPage = BrandLook.shared.page != nil
        content
            .scrollContentBackground(setsPage ? .hidden : .automatic)
            .background {
                if setsPage {
                    Brand.page.ignoresSafeArea()
                }
            }
    }
}

/// The rows of a Section. With Standard it sets nothing, so the system draws them; with another
/// look they take the look's card colour, so they sit on its page as the Board's cards do.
private struct LookRows: ViewModifier {
    func body(content: Content) -> some View {
        if let card = BrandLook.shared.card {
            content.listRowBackground(card)
        } else {
            content
        }
    }
}

/// Keeps the look of the whole app in step with the vault's choice, and sets the tint for a look
/// with its own accent. Nil leaves the app's own tint, the tile.
private struct LookRoot: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .tint(BrandLook.shared.accent)
            .onChange(of: model.vault.app.look, initial: true) { _, look in
                BrandLook.shared.apply(look)
            }
    }
}

extension View {
    /// Put on every Form and List, at the end of its modifiers.
    func lookPage() -> some View {
        modifier(LookPage())
    }

    /// Put on every Section, at the end of its modifiers.
    func lookRows() -> some View {
        modifier(LookRows())
    }

    /// Once, at the root of the app, inside the model's environment.
    func lookRoot() -> some View {
        modifier(LookRoot())
    }
}

/// Settings, Look: a card for each look with a small preview, and Hear it for the voice it suggests.
/// Choosing a look that suggests a voice asks once whether to use the voice too, and nothing changes
/// the voice without that tap.
struct LookSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var asking: Look?

    private var chosen: Look { model.vault.app.look }

    var body: some View {
        List {
            ForEach(Look.allCases) { look in
                Section {
                    Button {
                        choose(look)
                    } label: {
                        LookCard(look: look, chosen: look == chosen)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(look == chosen ? .isSelected : [])
                    Button("Hear it") { hear(look) }
                        .accessibilityLabel("Hear \(look.name)'s voice")
                } footer: {
                    if look == Look.allCases.last {
                        FooterText(Self.footer)
                    }
                }
                    .lookRows()
            }
        }
        .navigationTitle("Look")
        .confirmationDialog("Use its voice too?", isPresented: Binding(
            get: { asking != nil },
            set: { if !$0 { asking = nil } }), titleVisibility: .visible, presenting: asking) { look in
            Button("Look and voice") {
                use(look)
                useVoice(of: look)
            }
            Button("Just the look") { use(look) }
            Button("Cancel", role: .cancel) {}
        } message: { look in
            Text("\(look.name) comes with the voice \(look.suggestedVoiceName ?? "you have now"). Any look works with any voice, and you can change it in Settings, Voice.")
        }
        .lookPage()
    }

    static let footer = "Only this device changes, and the widget keeps the standard look. The words are the same in every look, and Increase Contrast and Reduce Transparency still apply."

    private func choose(_ look: Look) {
        guard look != chosen else { return }
        if look.suggestedVoiceName != nil {
            asking = look
        } else {
            use(look)
        }
    }

    private func use(_ look: Look) {
        model.update { $0.app.look = look }
    }

    /// The look's voice, among the voices that come with Inglenook. Nil if this build hasn't got it.
    private func starter(for look: Look) -> MadeVoice? {
        guard let name = look.suggestedVoiceName else { return nil }
        return MadeVoice.starters.first { $0.name == name }
    }

    /// Makes the look's voice the one that speaks: one already made with its name, or a copy of the
    /// starter, listed in Settings, Voice to change or delete. With no such voice, nothing changes.
    private func useVoice(of look: Look) {
        guard let starter = starter(for: look) else { return }
        model.update { vault in
            if let made = vault.voice.made.first(where: { $0.name == starter.name }) {
                vault.voice.speaksWith = made.id
            } else if vault.voice.save(starter) {
                vault.voice.speaksWith = starter.id
            }
        }
    }

    /// The sample in the look's voice, or in the voice chosen now if the look has none here.
    private func hear(_ look: Look) {
        let voice: SpokenVoice = starter(for: look).map { .made($0, fallback: model.vault.voice.identifier) }
            ?? model.vault.voice.spoken
        AnswerSpeaker.shared.speak(VoiceSettingsSection.sample, voice: voice)
    }
}

/// One look's card: its name, a line about it, and a small preview in its own colours.
private struct LookCard: View {
    let look: Look
    let chosen: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(look.name)
                    .font(.headline)
                Spacer(minLength: 8)
                if chosen {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                }
            }
            Text(look.summary)
                .font(.subheadline)
                .foregroundStyle(Brand.inkMuted)
            LookPreview(look: look)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(chosen ? "Chosen" : "")
    }
}

/// A small live preview: the page, a display title, a card with an event and Confirm, drawn in the
/// look's colours whatever look is chosen now. Standard's are the system's own.
private struct LookPreview: View {
    let look: Look

    private var page: Color { look.setsColours ? Color(look: look.colours.page) : Brand.systemPage }
    private var card: Color { look.setsColours ? Color(look: look.colours.card) : Surface.systemCard }
    private var accent: Color { look.setsAccent ? Color(look: look.colours.accent) : Color("AccentColor") }
    private var onAccent: Color { look.setsAccent ? Color(look: look.colours.onAccent) : Color("OnTile") }

    private var titleFont: Font {
        look.displayTitles == .expanded
            ? .system(.title3, weight: .semibold).width(.expanded)
            : .system(.title3, design: .serif, weight: .semibold)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tuesday 8 December")
                .font(titleFont)
                .foregroundStyle(Color.primary)
            HStack(spacing: 8) {
                Text("17:00 Swimming")
                    .font(.subheadline)
                    .foregroundStyle(Color.primary)
                Spacer(minLength: 8)
                Text("Confirm")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(onAccent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(accent, in: Capsule())
            }
            .padding(10)
            .background(card, in: RoundedRectangle(cornerRadius: 10))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(page, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityHidden(true)
    }
}
