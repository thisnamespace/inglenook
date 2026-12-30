import InglenookCore
import SwiftUI

/// While a conversation out loud goes on under a sheet, the foot of the screens and the bar over the tabs
/// are behind it, and so is the dark call screen. The sheet has its own, so there is always something in
/// reach that says how it stands and ends it. Put on by `talksInFront`.
struct TalkBarInSheet: ViewModifier {
    /// The sheet has a Talk button of its own, which does both already.
    let hasTalkButton: Bool

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if HandsFreeCall.shared.isOn, !hasTalkButton { TalkBarOverSheet() }
            }
            .overlay {
                if HandsFreeCall.shared.dimmed { HandsFreeCallScreen() }
            }
        #else
        content
        #endif
    }
}

#if os(iOS)
private struct TalkBarOverSheet: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    private var call: HandsFreeCall { .shared }

    private var status: String {
        if call.hasQueued { return "Got that" }
        if VoicePresence.shared.speaking { return "Speaking" }
        return call.answering ? "Thinking" : "Listening"
    }

    var body: some View {
        // One under the other at the largest text, so neither is cut.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Label(status, systemImage: "waveform")
                .font(.headline)
                .foregroundStyle(Color.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Stop talking", systemImage: "stop.fill") {
                Task { await call.end() }
            }
            .buttonStyle(CollectionFootButtonStyle(prominent: true))
            .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: false)
            .accessibilityLabel("Stop the conversation")
            .accessibilityIdentifier("sheet-talk-stop")
        }
        .frame(maxWidth: 640)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(Brand.page)
        .overlay(alignment: .top) { Divider() }
    }
}
#endif
