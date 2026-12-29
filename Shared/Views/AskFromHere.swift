import SwiftUI
import InglenookCore

// Asking from where you are (Michael, 24 Dec 2026: asking for something should not mean going to
// the Ask screen). Today, To do and the Board carry a bar at the foot. It opens the same
// conversation as the Ask tab in a sheet over the screen you are on, so the answer, and any change
// to confirm, appears there. Nothing new reaches a brain: it is `AskPage`, the Ask tab's own screen,
// with the same thread, the same toolbar, the same consent sheet and the same rules. The tab is the
// main way in, and where Siri, the menus and a question handed over from another screen go; this is
// that screen brought to where you are.

/// The sentence under the thread. It says what happened on the last turn: who answered, whether a
/// request was made and where it went. It never describes the brain that is only chosen: with
/// Claude chosen and no key, nothing was sent, and it says so. The words are `AskFooterWords`.
@MainActor
enum AskFooter {
    static func words(_ model: AppModel) -> AskFooterWords.Words {
        guard let last = model.exchanges.last else {
            // Nothing asked yet: what a first question would do, as things stand.
            let brain = model.brain(for: .ask)
            let ready = (try? model.checkReady(brain)) != nil
            return AskFooterWords.words(.init(brain: brain.kind, outcome: .notAsked, hosts: brain.hosts, ready: ready))
        }
        guard let brain = last.brain else {
            // Read by plain code on this device: a pasted answer, or a turn no brain was asked.
            return AskFooterWords.Words(
                text: last.pasted
                    ? "Claude's answer was pasted by you and read on this device. Nothing was sent."
                    : "Answered on this device by Inglenook. Nothing left this device.",
                listedInSentLog: false)
        }
        if let result = last.result {
            let sources = result.sentSources?.map { ConnectorManifest.manifest(for: $0).name }
            return AskFooterWords.words(.init(brain: brain.kind, outcome: .answered, sentTo: result.sentTo,
                                              hosts: brain.hosts, sources: sources))
        }
        if last.error != nil {
            return AskFooterWords.words(.init(brain: brain.kind, outcome: .failed, sentTo: last.triedHost, hosts: brain.hosts))
        }
        return AskFooterWords.words(.init(brain: brain.kind, outcome: .asking, hosts: brain.hosts))
    }
}

/// Ask, over the screen you were on. The same screen as the Ask tab, with Done.
struct AskSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    #if os(iOS)
    @State private var detent: PresentationDetent = .medium
    #endif

    var body: some View {
        NavigationStack {
            AskPage(overAnotherScreen: true)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .solidHeader()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
        #else
        .presentationDetents([.medium, .large], selection: $detent)
        // A change waiting for a tap opens at full height, so its Confirm and Skip are in view.
        .onAppear { if !model.pending.isEmpty { detent = .large } }
        #endif
        // While this is up, the Ask tab leaves the consent sheet to it: one request, one sheet.
        .onAppear { model.askingOverAnotherScreen = true }
        .onDisappear { model.askingOverAnotherScreen = false }
    }
}

/// The bar at the foot of a screen that opens `AskSheet`. Shown when Ask has a brain to answer, or a
/// thread already under way. With no brain there is nothing to ask: adding by hand stays where it is
/// on each screen (rule 12).
private struct AsksFromHere: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var asking = false

    private var name: String { model.vault.app.assistantName ?? AssistantName.standard }

    private var label: String {
        let waiting = model.pending.count
        if waiting > 0 {
            return "Ask \(name). \(waiting) waiting for you"
        }
        return model.exchanges.isEmpty ? "Ask \(name)" : "Back to your conversation"
    }

    /// True when the bar or the button shows: Ask has a brain to answer, or a thread under way.
    private var shows: Bool { model.brainAvailable || !model.exchanges.isEmpty }

    /// True when the full-width bar shows: below the accessibility sizes, which have the round button.
    private var barShows: Bool { shows && !typeSize.isAccessibilitySize }

    /// The round button's room at the foot: 50 points and 6 above and below it.
    private let compactRoom: CGFloat = 62

    func body(content: Content) -> some View {
        content
            // A bar, not an inset: the list reaches it as it does the tab bar (docs/design/native.md).
            .safeAreaBar(edge: .bottom) {
                if barShows {
                    Button {
                        asking = true
                    } label: {
                        Label {
                            // `Color.primary`: the tint on a bordered button's fill fails the
                            // accessibility audit's contrast check.
                            Text(label).foregroundStyle(Color.primary)
                        } icon: {
                            Image(systemName: "bubble.left")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityHint("Opens Ask over this screen")
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    // Opaque. Each see-through way was tried on 25 Dec 2026, on an iPad mini: the
                    // field on glass, on the bar material, the bar material behind the whole bar,
                    // and no fill over the system's hard scroll edge. In each the audit sampled the
                    // rows behind the field's words and failed their contrast. On an iPhone or an
                    // iPad it is the page's own colour, not white: a white band cut the rows in half
                    // with a hard edge (design pass, 26 Dec 2026). The words stay `Color.primary`, on
                    // the button's tinted fill over the page, in light and dark. The Mac is as it was.
                    #if os(iOS)
                    .background(Brand.page)
                    #else
                    .background(.background)
                    #endif
                }
            }
            // At the accessibility sizes the full-width bar wrapped to four lines and, with the tab
            // bar, took two fifths of the screen (Michael's decision, 24 Dec 2026). A round button
            // instead, a fixed size, with the same words for VoiceOver; the Ask tab's badge says how
            // many changes wait. It floats over the list rather than sitting in a bar: a bar the
            // width of the screen took the taps meant for a row showing through beside the button.
            // The list keeps room at its foot, so its last row scrolls clear of the button. A
            // content margin on the scroll content, the system's own room at the end of a list:
            // padding the safe area left the last row under the button when scrolled to the end.
            // Nil below the accessibility sizes, so the list keeps its own margin there.
            .contentMargins(.bottom, shows && typeSize.isAccessibilitySize ? compactRoom : nil, for: .scrollContent)
            .overlay(alignment: .bottomTrailing) {
                if shows, typeSize.isAccessibilitySize {
                    Button {
                        asking = true
                    } label: {
                        Image(systemName: "bubble.left.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .frame(width: 36, height: 36)
                    }
                    // Solid, not glass or a tint: a symbol on either fails the contrast audit.
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.circle)
                    .foregroundStyle(Brand.onTile)
                    .accessibilityLabel(label)
                    .accessibilityHint("Opens Ask over this screen")
                    .padding(.horizontal)
                    .padding(.vertical, 6)
                }
            }
            .sheet(isPresented: $asking) {
                AskSheet()
                    .environment(model)
            }
            #if DEBUG
            // For a screenshot of the sheet, which no launch argument could reach: in UI test
            // mode `-InglenookOpenAskSheet` opens it as a tap on the bar does.
            .onAppear {
                if model.isUITest, ProcessInfo.processInfo.arguments.contains("-InglenookOpenAskSheet") { asking = true }
            }
            #endif
    }
}

extension View {
    /// Puts the Ask bar at the foot of this screen.
    func asksFromHere() -> some View {
        modifier(AsksFromHere())
    }
}
