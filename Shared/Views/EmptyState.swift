import SwiftUI

/// Used instead of ContentUnavailableView, whose title doesn't fully follow Dynamic Type
/// (Apple's accessibility audit flags it). Every font here is a text style, so it scales.
struct EmptyState: View {
    let title: String
    let systemImage: String
    let message: String
    /// True when the message only says how the screen works. It then shows while Show tips is on
    /// in Settings, like a `TipText`.
    var tip = false
    @Environment(AppModel.self) private var model: AppModel?
    @ScaledMetric(relativeTo: .largeTitle) private var archWidth: CGFloat = 72

    private var showsMessage: Bool { !tip || (model?.vault.app.showTips ?? true) }

    var body: some View {
        // Grows with the text, up to a point, so the words keep the room at the largest sizes.
        let width = min(archWidth, 120)
        VStack(spacing: 8) {
            // The symbol stands in the arch: one of the few places the brand's shape appears
            // (docs/design/components/EmptyState.md). The arch and its symbol take the tint; the
            // screen behind them does not.
            Image(systemName: systemImage)
                .font(.largeTitle)
                .foregroundStyle(Color.accentColor)
                .frame(width: width, height: width * 88 / 72)
                .background(Brand.tileWash,
                            in: UnevenRoundedRectangle(topLeadingRadius: width / 2, bottomLeadingRadius: 8,
                                                       bottomTrailingRadius: 8, topTrailingRadius: width / 2))
                .padding(.bottom, 8)
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
                .foregroundStyle(Color.primary)
                .multilineTextAlignment(.center)
            if showsMessage {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Brand.inkMuted)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        // In a list iOS starts a row's line under its first words, which are in the middle here, so it was half a line.
        .listRowSeparator(.hidden)
        .accessibilityElement(children: .combine)
    }
}

/// Section footer text in `Brand.inkMuted`. iOS's default footer grey falls just under the
/// contrast threshold on grouped backgrounds, and Apple's audit flags it; this grey passes, and
/// keeps an explanation quieter than the controls it explains.
struct FooterText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        // Plain, with no invisible characters to keep an address whole: in a footer they made the
        // audit find the text clipped on an iPad at the large sizes (25 Dec 2026), with or without
        // a label of the plain words. So a footer may still hyphenate a long host.
        Text(text)
            .foregroundStyle(Brand.inkMuted)
    }
}

extension String {
    /// The text with each web address, such as api.anthropic.com, kept from being hyphenated. At
    /// the largest text sizes iOS hyphenated a host like a word ("an-thropic"), which reads as a
    /// different address. SwiftUI has no switch for hyphenation, so each address gets invisible
    /// characters: a word joiner between its letters, so no line breaks or hyphenates inside a
    /// part, and a zero-width space after each dot, so a long address still wraps, at a dot. Other
    /// words are left to hyphenate as usual.
    ///
    /// For showing only. VoiceOver, the UI tests and anything copied want the address as it is,
    /// so give a view built from this the plain text as its accessibility label.
    var addressesKeptWhole: String {
        guard contains(".") else { return self }
        // A run of labels joined by dots, ending in one of two or more letters: hosts and the end
        // of an email address, not "e.g." or "2.5".
        let address = #/[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}/#
        return replacing(address) { match in
            var whole = ""
            var previous: Character?
            for character in match.output {
                if let previous {
                    whole.append(previous == "." ? "\u{200B}" : "\u{2060}")
                }
                whole.append(character)
                previous = character
            }
            return whole
        }
    }
}

/// A footer that only says how a list works, such as "Press Return to add it". It shows while
/// Show tips is on in Settings, where a new install starts, and goes once the person switches it
/// off. A line that says where something is kept or sent is a `FooterText`, and always shows.
struct TipText: View {
    @Environment(AppModel.self) private var model: AppModel?
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        if model?.vault.app.showTips ?? true {
            FooterText(text)
        }
    }
}

/// A section header drawn by Inglenook, in `Brand.inkMuted` as the brand asks, the same colour as a
/// footer. Every header Inglenook draws uses this, on a sheet too, so they all read alike. It is a
/// fixed colour, not the hierarchical `.secondary`, which resolves against the system's grey.
/// Over a card on the home screen it is in ink, as the other headings there are.
struct SectionHeader: View {
    @Environment(\.headingInInk) private var headingInInk
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).foregroundStyle(headingInInk ? Color.primary : Brand.inkMuted) }
}

/// A label and its value, used instead of LabeledContent, whose grey value fails the audit. The
/// value is in `Brand.inkMuted`, and goes under the label at the largest text sizes, where the
/// two side by side break words letter by letter.
struct ValueRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var widthClass
    let label: String
    let value: String
    init(_ label: String, value: String) {
        self.label = label
        self.value = value
    }
    var body: some View {
        Group {
            // Only where the row is narrow, an iPhone: an iPad or a Mac has room for both side by
            // side at any text size. The audit, which runs on an iPad, also reports a stacked
            // value as clipped whichever way it is stacked.
            // A host in the value, such as an Ollama server's, is kept whole at the accessibility
            // sizes, where iOS hyphenated it: never split a word with a hyphen (27 Dec 2026).
            if typeSize.isAccessibilitySize, widthClass == .compact {
                Text("\(Text(label))\n\(Text(value.addressesKeptWhole).foregroundStyle(Brand.inkMuted))")
                    // Read as it is side by side: "Name, value".
                    .accessibilityLabel("\(label), \(value)")
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Text(label)
                    Spacer(minLength: 16)
                    Text(typeSize.isAccessibilitySize ? value.addressesKeptWhole : value)
                        .foregroundStyle(Brand.inkMuted).multilineTextAlignment(.trailing)
                        .accessibilityLabel(value)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A server's host, such as api.anthropic.com, as a row of its own. A host is never put in a
/// footer, where iOS may hyphenate it into a different address (Michael's answer 97, 27 Dec 2026).
/// Kept whole at the accessibility sizes, as `ValueRow` keeps one, and heard as it is.
struct HostRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let host: String

    var body: some View {
        Text(typeSize.isAccessibilitySize ? host.addressesKeptWhole : host)
            .accessibilityLabel(host)
    }
}

/// A label and an address, such as a Home Assistant's. Side by side they are on one line, with a long
/// address shortened in the middle: iOS hyphenated one like a word when it wrapped
/// ("homeassistant.loc-al:8123"), which reads as a different address (Michael, 27 Dec 2026: never
/// split a word with a hyphen). At the largest text sizes it wraps at a dot instead, whole, since
/// little was left of one cut in the middle (30 Dec 2026). VoiceOver hears it whole, and the row
/// leads to a screen with all of it.
struct AddressRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var widthClass
    let label: String
    let address: String
    init(_ label: String, address: String) {
        self.label = label
        self.address = address
    }

    var body: some View {
        NavigationLink {
            AddressScreen(title: label, address: address)
        } label: {
            Group {
                // Stacked where a narrow row has too little room beside the label, as `ValueRow` is.
                if typeSize.isAccessibilitySize, widthClass == .compact {
                    VStack(alignment: .leading) {
                        Text(label)
                        Text(address.addressesKeptWhole)
                            .foregroundStyle(Brand.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(alignment: .firstTextBaseline) {
                        Text(label)
                        Spacer(minLength: 16)
                        shortened
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(label), \(address)")
        }
    }

    private var shortened: some View {
        Text(address)
            .foregroundStyle(Brand.inkMuted)
            .lineLimit(1)
            .truncationMode(.middle)
    }
}

/// An address in full, where `AddressRow` leads. It wraps only at a dot, never hyphenated.
struct AddressScreen: View {
    let title: String
    let address: String

    var body: some View {
        Form {
            Section {
                Text(address.addressesKeptWhole)
                    .fixedSize(horizontal: false, vertical: true)
                    // The invisible characters that keep it whole are for showing only.
                    .accessibilityLabel(address)
            }
            .lookRows()
        }
        .pushedTitle(title)
        .lookPage()
    }
}

/// What happened, said in a row where it happened: a result, a refusal or a failure, in place of
/// an alert that has to be dismissed. The symbol and the colour support the words (brand.md).
struct NoticeRow: View {
    enum Kind {
        /// It worked.
        case done
        /// Something is waiting, or didn't go as asked.
        case warning
        /// Refused or failed.
        case problem
        /// Neither: a plain fact.
        case note

        var systemImage: String {
            switch self {
            case .done: "checkmark.circle"
            case .warning: "exclamationmark.triangle"
            case .problem: "exclamationmark.octagon"
            case .note: "info.circle"
            }
        }

        var ink: Color {
            switch self {
            case .done: Brand.tileInk
            case .warning: Brand.emberInk
            case .problem: Brand.danger
            case .note: Brand.inkMuted
            }
        }
    }

    let text: String
    let kind: Kind

    init(_ text: String, kind: Kind = .note) {
        self.text = text
        self.kind = kind
    }

    var body: some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            // The words say it; the symbol only supports them, so VoiceOver skips it.
            Image(systemName: kind.systemImage).foregroundStyle(kind.ink).accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        // VoiceOver hears it come and change: a wrong PIN or a failed save was silent. A plain fact, and a
        // warning that is on a screen from the start, are read when they are reached.
        .onAppear { if kind == .problem || kind == .done { announce() } }
        .onChange(of: text) { _, _ in announce() }
    }

    private func announce() { AccessibilityNotification.Announcement(text).post() }
}

extension View {
    /// For keys, model names and addresses: no capitals or autocorrect on iPhone and iPad.
    func plainInput() -> some View {
        #if os(iOS)
        self.textInputAutocapitalization(.never).autocorrectionDisabled()
        #else
        self.autocorrectionDisabled()
        #endif
    }

    func urlKeyboard() -> some View {
        #if os(iOS)
        self.keyboardType(.URL)
        #else
        self
        #endif
    }
}

/// A row in Settings, as in Apple's Settings app: a small symbol on a coloured square, the name,
/// and the current value on the right. VoiceOver reads the name and the value; the symbol is decoration.
struct SettingsRow: View {
    let label: String
    var value: String?
    let systemImage: String
    let tint: Color

    init(_ label: String, value: String? = nil, systemImage: String, tint: Color) {
        self.label = label
        self.value = value
        self.systemImage = systemImage
        self.tint = tint
    }

    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 29
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // The square stops growing at 44 points, so the words keep the room at the largest sizes.
        let side = min(side, 44)
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: side * 0.55, weight: .medium))
                // White on the tile in light, dark on it in dark, where the tile's colour is the
                // lighter one: white there is hard to see.
                .foregroundStyle(Surface.card)
                .frame(width: side, height: side)
                // A flat fill: the brand uses no gradients (docs/design/brand.md).
                .background(tint, in: RoundedRectangle(cornerRadius: side * 0.24))
                .accessibilityHidden(true)
            if typeSize.isAccessibilitySize {
                // No room for the value beside the name: it goes underneath, and neither breaks mid-word.
                // One text over two lines: two stacked texts in a row are reported as clipped by the audit.
                if let value {
                    Text("\(Text(label))\n\(Text(value).foregroundStyle(Brand.inkMuted))")
                        // Read as it is at the other sizes: "Name, value".
                        .accessibilityLabel("\(label), \(value)")
                } else {
                    Text(label)
                }
            } else {
                Text(label)
                if let value {
                    Spacer(minLength: 16)
                    // `Brand.inkMuted`: the system's grey misses the audit's contrast on a grouped row.
                    Text(value)
                        .foregroundStyle(Brand.inkMuted)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The longer explanation behind a setting, one tap away, so the screen itself keeps to a
/// sentence. Privacy facts stay in full here: what is read, what is kept and what is sent.
struct HowThisWorksLink: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    let paragraphs: [String]

    init(_ title: String = "How this works", paragraphs: [String]) {
        self.title = title
        self.paragraphs = paragraphs
    }

    var body: some View {
        NavigationLink(title) {
            List {
                ForEach(paragraphs, id: \.self) { paragraph in
                    // An address in it, such as homeassistant.local:8123, kept whole at the
                    // accessibility sizes, where iOS hyphenated it, as in Ask's answers.
                    Text(typeSize.isAccessibilitySize ? paragraph.addressesKeptWhole : paragraph)
                        .accessibilityLabel(paragraph)
                }
            }
            .lookPage()
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
    }
}

/// The page and card colours of a grouped list, for a screen Inglenook lays out itself (the Board,
/// Now), so it sits on the same ground as the lists beside it. Both follow the look chosen in
/// Look and voice, and are the system's own with Standard.
enum Surface {
    static var page: Color { Brand.page }

    static var card: Color { BrandLook.shared.card ?? systemCard }

    static var systemCard: Color {
        #if os(iOS)
        Color(uiColor: .secondarySystemGroupedBackground)
        #else
        Color(nsColor: .controlBackgroundColor)
        #endif
    }
}

/// What just happened, floating above the foot of the screen on the system's glass, with Undo
/// where there is one. It takes the place of an alert that had to be dismissed before anything
/// else could be done. One with no Undo goes by itself after a few seconds, unless VoiceOver is on.
private struct ResultBanner: ViewModifier {
    @Binding var message: String?
    /// Whether the message is a refusal or a failure.
    let problem: Bool
    /// Nil when there is nothing to undo.
    let undo: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom) {
                if let message {
                    banner(message)
                        .padding(.horizontal)
                        .padding(.bottom, 8)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.default, value: message)
            .task(id: message) {
                guard let shown = message else { return }
                AccessibilityNotification.Announcement(shown).post()
                guard undo == nil, !voiceOver else { return }
                try? await Task.sleep(for: .seconds(6))
                if !Task.isCancelled, message == shown { message = nil }
            }
    }

    private func banner(_ text: String) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        return layout {
            Label {
                Text(text)
            } icon: {
                Image(systemName: problem ? "exclamationmark.octagon" : "checkmark.circle")
                    .foregroundStyle(problem ? Brand.danger : Brand.tileInk)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("result.text")
            HStack(spacing: 4) {
                if let undo {
                    Button("Undo") {
                        message = nil
                        undo()
                    }
                    .buttonStyle(.borderless)
                    .frame(minWidth: 44, minHeight: 44)
                }
                Button {
                    message = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .tint(.primary)
                .accessibilityLabel("Dismiss")
                .accessibilityIdentifier("result.dismiss")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }
}

extension View {
    /// Shows `message` at the foot of the screen until it is dismissed or replaced.
    func resultBanner(_ message: Binding<String?>, problem: Bool = false, undo: (() -> Void)? = nil) -> some View {
        modifier(ResultBanner(message: message, problem: problem, undo: undo))
    }
}

/// A pushed screen's title. A large title doesn't wrap, so at the accessibility text sizes one of
/// more than about 12 letters was cut short ("Bills and ren"). There it goes inline, as
/// `BrainKeyView` does, and so it does on an iPad, where a large one sat at the window's edge, away from the column
/// its page is in. On an iPhone it stays large at every other size.
struct PushedTitle: ViewModifier {
    let title: Text
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.pushesLargeTitles) private var pushesLargeTitles
    @Environment(\.titlesStayInBar) private var titlesStayInBar
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var widthClass
    private var isSmall: Bool { typeSize.isAccessibilitySize || titlesStayInBar || widthClass == .regular }
    #endif

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(isSmall ? .inline : pushesLargeTitles ? .large : .automatic)
            #endif
            .solidHeader()
    }
}

extension EnvironmentValues {
    /// Set round the pages of a tab whose first title sits in the bar, as Settings' and Family's do. A page left to itself
    /// takes its title's place from the page before it, which may not have its own yet when the two come together, as after
    /// a lock. These keep their own, under Back.
    @Entry var pushesLargeTitles = false
    /// Set round the pages Home shows in its own place. A large title there went under the header.
    @Entry var titlesStayInBar = false
}

extension View {
    /// `navigationTitle`, inline at the accessibility text sizes so a long title isn't cut.
    func pushedTitle(_ title: LocalizedStringKey) -> some View {
        modifier(PushedTitle(title: Text(title)))
    }

    /// For a title made of the family's own words, such as a name.
    @_disfavoredOverload
    func pushedTitle<S: StringProtocol>(_ title: S) -> some View {
        modifier(PushedTitle(title: Text(title)))
    }
}
