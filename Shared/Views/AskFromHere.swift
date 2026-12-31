import SwiftUI
import InglenookCore
#if os(iOS)
import UIKit
#endif

// Asking from where you are (Michael, 24 Dec 2026: asking for something should not mean going to
// another screen). One bar, "Ask or tell Inglenook" with a microphone, sits above the tabs on all four and on
// the pages inside them (Michael, 30 Dec 2026). On Home its words open the conversation in place. Elsewhere they
// open the same conversation in a sheet over the page you are on, so the answer, and any change to confirm,
// appears there. Nothing new reaches a brain: it is `AskPage`, with the same thread, the same toolbar, the same
// consent sheet and the same rules.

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

/// The conversation, over the page you were on. The same as on Home, with Close.
struct AskSheet: View {
    @Environment(AppModel.self) private var model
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
                .wayOut(.close)
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
        #else
        .presentationDetents([.medium, .large], selection: $detent)
        // A change waiting for a tap opens at full height, so its Confirm and Skip are in view.
        .onAppear { if !model.pending.isEmpty { detent = .large } }
        // The keyboard takes a half-height sheet to full height. It stays there when the keyboard goes, as it
        // does on Send, so the question just sent stays in view.
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in detent = .large }
        #endif
        // While this is up, it shows the consent sheet and the distress card: one request, one sheet. The
        // box has the button that ends the conversation, and a page opened from it has the sheet's bar.
        .talksInFront()
    }
}

/// A tab's own pages with the bar under them. The bar is beside the navigation stack and not inside it, so a page
/// opened from another keeps it too, and what scrolls ends above it. An inset round the stack hid the end of a
/// short page (Michael's iPhone, 29 Dec 2026), which this can't.
struct OverTheBar<Pages: View, Bar: View>: View {
    @ViewBuilder let pages: Pages
    @ViewBuilder let bar: Bar
    /// While the keyboard is up the page needs the room, and what is being typed isn't for Inglenook.
    @State private var isTyping = false

    var body: some View {
        VStack(spacing: 0) {
            pages.frame(maxWidth: .infinity, maxHeight: .infinity)
            // It stays while a conversation goes on, since it is the way to stop one.
            if !isTyping || TalkNow.standing != .idle { bar }
        }
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in isTyping = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in isTyping = false }
        #endif
    }
}

/// The bar under a tab's pages, with the conversation in a sheet. With no brain it is Quick add, on every tab alike
/// (rule 12).
private struct AsksFromHere: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var asking = false

    func body(content: Content) -> some View {
        OverTheBar {
            content
        } bar: {
            HomeTalkBar(openConversation: { asking = true })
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
    /// Puts the bar to ask or tell Inglenook under this tab's pages. Round the navigation stack, not inside it.
    func asksFromHere() -> some View {
        modifier(AsksFromHere())
    }
}
