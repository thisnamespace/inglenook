import AVFoundation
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
        self.init(uiColor: UIColor(look: pair))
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

#if os(iOS)
private extension UIColor {
    convenience init(look pair: LookPair) {
        self.init { traits in
            let colour = pair.colour(dark: traits.userInterfaceStyle == .dark)
            return UIColor(red: CGFloat(colour.red) / 255, green: CGFloat(colour.green) / 255,
                           blue: CGFloat(colour.blue) / 255, alpha: 1)
        }
    }
}

/// Gives the window itself a look's tint. An iPad's tab bar takes the window's, and kept the tile for the tab you are on.
private struct WindowTint: UIViewRepresentable {
    /// Nil for the app's own.
    let colour: UIColor?

    func makeUIView(context: Context) -> Holder { Holder() }

    func updateUIView(_ view: Holder, context: Context) { view.colour = colour }

    final class Holder: UIView {
        var colour: UIColor? {
            didSet { window?.tintColor = colour }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            window?.tintColor = colour
        }
    }
}
#endif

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
    }
}

/// The page behind a Form or List. With Standard it sets no colour; with another look it hides the
/// system's page and puts the look's behind it. Rows take the look's card through `lookRows()`. In a wide
/// window it keeps the rows to a width that reads well, in every look (`keptToReadingWidth`). The header over it is solid,
/// so no row shows through the title.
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
            #if os(iOS)
            .disclosureGroupStyle(OpensInPlace())
            #endif
            .keptToReadingWidth()
            .solidHeader()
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

    /// Nil follows the device.
    private var scheme: ColorScheme? {
        switch model.vault.app.appearance {
        case .automatic: nil
        case .light: .light
        case .dark: .dark
        }
    }

    func body(content: Content) -> some View {
        content
            .tint(BrandLook.shared.accent)
            // `Color.accentColor` as well, which the tint alone leaves as the tile.
            .accentColor(BrandLook.shared.accent)
            #if os(iOS)
            .background {
                let look = model.vault.app.look
                WindowTint(colour: look.setsAccent ? UIColor(look: look.colours.accent) : nil).accessibilityHidden(true)
            }
            #endif
            .preferredColorScheme(scheme)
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

    /// On a sheet of rows that opens at half the screen. At that height iOS draws the sheet as glass, and what it is over
    /// showed through the rows, and their words failed contrast: home's teal Talk bar and cards under What Home shows (29 Dec
    /// 2026). The choices at a spending limit, over the page that asked, failed the same way on an iPad (31 Dec 2026).
    func solidSheet() -> some View {
        #if os(iOS)
        presentationBackground { Brand.page }
        #else
        self
        #endif
    }

    /// Once, at the root of the app, inside the model's environment.
    func lookRoot() -> some View {
        modifier(LookRoot())
    }
}

/// You, Look and voice: a card for each look with a small preview, and Hear it for the two voices it
/// suggests, a woman's and a man's. Choosing a look that suggests a voice asks once whether to use
/// one of them too, and nothing changes the voice without that tap.
struct LookSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var asking: Look?
    /// Where the speech model can't run, Apple's voice reads whatever is chosen.
    @State private var modelRuns = KokoroSpeechEngine.shared.mightRun

    private var chosen: Look { model.vault.app.look }

    /// The voice that reads now, whichever kind it is: the one ticked in Reading voice.
    private var voiceName: String {
        let voice = model.vault.voice
        if modelRuns, let made = voice.readingVoice(language: VoiceLibrary.language) { return made.name }
        return VoiceLibrary.voice(saved: voice.identifier)?.name ?? "Standard"
    }

    var body: some View {
        List {
            Section {
                Picker("Light or dark", selection: Binding(
                    get: { model.vault.app.appearance },
                    set: { new in model.update { $0.app.appearance = new } })) {
                    ForEach(LookAppearance.allCases) { Text($0.name).tag($0) }
                }
                NavigationLink {
                    VoiceSettingsView()
                } label: {
                    // Not "Voice", which is the row in Settings: VoiceOver read the two alike (Michael, 29 Dec 2026).
                    ValueRow(SettingsPlace.voice.title, value: voiceName)
                }
            } footer: {
                FooterText("Automatic follows this device.")
            }
            .lookRows()
            ForEach(Look.allCases) { look in
                Section {
                    Button {
                        choose(look)
                    } label: {
                        LookCard(look: look, chosen: look == chosen)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(look == chosen ? .isSelected : [])
                    hearIt(look)
                } footer: {
                    if look == Look.allCases.last {
                        FooterText(Self.footer)
                    }
                }
                .lookRows()
            }
        }
        .pushedTitle(SettingsPlace.look.title)
        // An alert, in the middle of the sheet. A dialog opened beside the look on an iPad, and past the sheet's edge.
        .alert("Use its voice too?", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
               presenting: asking) { look in
            let offer = offers(for: look)
            if let woman = offer.woman.changes {
                Button("The woman's voice, \(woman.name)") {
                    use(look)
                    useVoice(woman)
                }
            }
            if let man = offer.man.changes {
                Button("The man's voice, \(man.name)") {
                    use(look)
                    useVoice(man)
                }
            }
            Button("Just the look, and keep my voice") { use(look) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Any look works with any voice, and you can change it in Look and voice, under your face on Home.")
        }
        .lookPage()
        .task { modelRuns = await KokoroSpeechEngine.shared.runs() }
        .onDisappear { AnswerSpeaker.shared.stopSample() }
    }

    static let footer = "Only this device changes. The widget keeps the standard look."

    /// Hear it: a menu of the woman's and the man's voice when the look has both here, and one
    /// button otherwise.
    @ViewBuilder private func hearIt(_ look: Look) -> some View {
        let offer = offers(for: look)
        if let woman = offer.woman.voice, let man = offer.man.voice {
            Menu("Hear it") {
                Button("The woman's voice, \(offer.woman.name ?? "the one you have now")") { hear(woman) }
                Button("The man's voice, \(offer.man.name ?? "")") { hear(man) }
            }
            .accessibilityLabel("Hear \(look.name)'s voices")
        } else {
            Button("Hear it") { hear(offer.woman.voice ?? offer.man.voice ?? model.vault.voice.spoken) }
                .accessibilityLabel("Hear \(look.name)'s voice")
        }
    }

    private func choose(_ look: Look) {
        guard look != chosen else { return }
        let offer = offers(for: look)
        if offer.woman.changes != nil || offer.man.changes != nil {
            asking = look
        } else {
            use(look)
        }
    }

    private func use(_ look: Look) {
        model.update { $0.app.look = look }
    }

    /// One of a look's two voices: how it speaks, its name, and the starter to use if choosing it
    /// changes the voice. All nil when this build has none of its names.
    private struct Offer {
        var voice: SpokenVoice?
        var name: String?
        var changes: MadeVoice?
    }

    /// The woman's and the man's voice a look offers here. Standard's woman's is the voice chosen
    /// now, if one is, so choosing Standard never changes it.
    private func offers(for look: Look) -> (woman: Offer, man: Offer) {
        let voices = look.suggestedVoices
        let settings = model.vault.voice
        func offer(_ names: [String]) -> Offer {
            // Not offered where this copy was built without them: Apple's voice would read instead.
            guard KokoroSpeechEngine.isInApp, let starter = LookVoices.first(of: names) else { return Offer() }
            return Offer(voice: .made(starter, fallback: settings.identifier), name: starter.name, changes: starter)
        }
        let chosenNow = settings.madeVoice != nil || settings.identifier != nil
        let woman = voices.womanKeepsChosen && chosenNow
            ? Offer(voice: settings.spoken, name: settings.madeVoice?.name, changes: nil)
            : offer(voices.woman)
        return (woman, offer(voices.man))
    }

    /// Makes a look's voice the one that speaks: one already made with its name, or a copy of the
    /// starter, listed in Look and voice, Reading voice to change or delete.
    private func useVoice(_ starter: MadeVoice) {
        model.update { vault in
            if let made = vault.voice.made.first(where: { $0.name == starter.name }) {
                vault.voice.speaksWith = made.id
            } else if vault.voice.save(starter) {
                vault.voice.speaksWith = starter.id
            }
        }
    }

    private func hear(_ voice: SpokenVoice) {
        // A made voice is heard in its own way of speaking, as it reads answers.
        if case .made(let made, let fallback) = voice {
            AnswerSpeaker.shared.hear(VoiceSettingsSection.sample, by: made, fallback: fallback)
        } else {
            AnswerSpeaker.shared.hear(VoiceSettingsSection.sample, voice: voice)
        }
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

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tuesday 8 December")
                .font(.title3.weight(.semibold))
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
