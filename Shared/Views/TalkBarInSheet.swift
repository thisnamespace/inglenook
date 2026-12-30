import InglenookCore
import SwiftUI

/// How the conversation out loud stands now, the same for whichever control shows it (`TalkControl`). A Mac
/// has no conversation out loud, and still reads answers.
@MainActor
enum TalkNow {
    static var standing: TalkStanding {
        #if os(iOS)
        let call = HandsFreeCall.shared
        return .of(isOn: call.isOn, answering: call.answering, speaking: VoicePresence.shared.speaking, hasQueued: call.hasQueued)
        #else
        return .of(isOn: false, answering: false, speaking: VoicePresence.shared.speaking, hasQueued: false)
        #endif
    }

    /// What a tap on the bar at the foot of home does.
    static var tap: TalkTap {
        #if os(iOS)
        let call = HandsFreeCall.shared
        return .on(isOn: call.isOn, answering: call.answering, speaking: VoicePresence.shared.speaking)
        #else
        return .on(isOn: false, answering: false, speaking: VoicePresence.shared.speaking)
        #endif
    }

    /// Ends all of it: the conversation, and whatever is being read out.
    static func stop() {
        #if os(iOS)
        if HandsFreeCall.shared.isOn {
            Task { await HandsFreeCall.shared.end() }
            return
        }
        #endif
        AnswerSpeaker.shared.stop()
    }
}

/// While a conversation out loud goes on under a sheet, the foot of the screens and the floating tile
/// are behind it, and so is the dark call screen. The sheet has its own bar, so there is always something
/// in reach that says how it stands and ends it. Put on by `talksInFront`, and not there while the sheet
/// shows a Talk button of its own, which does both already.
struct TalkBarInSheet: ViewModifier {
    @Environment(HomeTalk.self) private var talk
    @Environment(\.talkSheet) private var sheet

    /// Something to stop. Sit with me says its own lines, and has its own way to stop them.
    private var isTalking: Bool {
        #if os(iOS)
        if HandsFreeCall.shared.isOn { return true }
        #endif
        return VoicePresence.shared.speaking && SitWithMeSession.shared.phase == .idle
    }

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isTalking, talk.layers.control(in: sheet) == .sheetBar { TalkBarOverSheet() }
            }
            #if os(iOS)
            .overlay {
                if HandsFreeCall.shared.dimmed { HandsFreeCallScreen() }
            }
            #endif
    }
}

private struct TalkBarOverSheet: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // One under the other at the largest text, so neither is cut.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Label(TalkNow.standing.words, systemImage: "waveform")
                .font(.headline)
                .foregroundStyle(Color.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Stop talking", systemImage: "stop.fill") { TalkNow.stop() }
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
