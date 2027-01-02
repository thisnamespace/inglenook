import InglenookCore
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

// What just happened, floating above the foot of the screen, with Undo where there is one. It
// takes the place of an alert that had to be dismissed before anything else could be done. There is one at a time:
// a new one takes the place of the last. It goes by itself (`ResultTime`), and what it said then stands.

/// The one line on show, and its time. In memory only. It holds what Undo needs, for five minutes at most, and drops
/// it as Inglenook locks (rule 6).
@MainActor
@Observable
final class ResultDesk {
    static let shared = ResultDesk()

    struct Line: Identifiable {
        let id = UUID()
        /// The screen that said it and is the only one to show it. Nil for what any screen with `saysWhatHappened`
        /// shows: something added, ticked off or deleted.
        let screen: UUID?
        let words: String
        /// Whether it is a refusal or a failure.
        let isProblem: Bool
        /// Nil when there is nothing to undo.
        let undo: (() -> Void)?
        fileprivate let letGo: () -> Void
    }

    private(set) var line: Line?
    /// The last line with an Undo, for "undo" said after it has gone. In memory only, for five minutes at most.
    @ObservationIgnored private var last: (words: String, undo: () -> Void, at: Date)?
    /// Something is being typed, so the line is hidden and its time waits.
    private(set) var isTyping = false
    @ObservationIgnored private var going: Task<Void, Never>?

    private init() {
        #if os(iOS)
        // The fields themselves, since a keyboard on a desk shows nothing on screen.
        for name in [UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification,
                     UIResponder.keyboardWillShowNotification] { watch(name, typing: true) }
        // The keyboard going counts too, for a field that goes with its sheet.
        for name in [UITextField.textDidEndEditingNotification, UITextView.textDidEndEditingNotification,
                     UIResponder.keyboardDidHideNotification] { watch(name, typing: false) }
        #endif
    }

    private func watch(_ name: Notification.Name, typing: Bool) {
        // For as long as Inglenook runs, so it is never taken off again.
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ResultDesk.shared.isTyping = typing }
        }
    }

    static var voiceOver: Bool {
        #if os(iOS)
        UIAccessibility.isVoiceOverRunning
        #else
        NSWorkspace.shared.isVoiceOverEnabled
        #endif
    }

    /// How long a line with Undo stays. "-InglenookUndoFor 20" beside "-InglenookUITestMode" makes it longer, for a
    /// busy Mac that can take that long to look.
    static var undoLasts: TimeInterval {
        let usual = ResultTime.lasts(hasUndo: true, voiceOver: voiceOver)
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-InglenookUITestMode"), let flag = arguments.firstIndex(of: "-InglenookUndoFor"), flag + 1 < arguments.count,
           let seconds = TimeInterval(arguments[flag + 1]) { return max(seconds, usual) }
        #endif
        return usual
    }

    /// Says it in place of whatever was there.
    /// - Parameters:
    ///   - screen: the screen that shows it, or nil for any with `saysWhatHappened`.
    ///   - canSayLater: whether "undo", said in Ask, may still take it back once the line has gone.
    ///   - letGo: told as it goes, however it goes.
    /// - Returns: the line, for `putAway(line:)`.
    @discardableResult
    func say(_ words: String, on screen: UUID? = nil, isProblem: Bool = false, undo: (() -> Void)? = nil,
             canSayLater: Bool = true, letGo: @escaping () -> Void = {}) -> UUID {
        putAway()
        let new = Line(screen: screen, words: words, isProblem: isProblem, undo: undo, letGo: letGo)
        line = new
        // Whatever it says, what came before it is no longer the last thing done.
        if !isProblem { last = canSayLater ? undo.map { (words, $0, Date()) } : nil }
        AccessibilityNotification.Announcement(words).post()
        let lasts = undo == nil ? ResultTime.lasts(hasUndo: false, voiceOver: Self.voiceOver) : Self.undoLasts
        going = Task {
            var clock = ResultClock(lasts: lasts)
            while !clock.isOver {
                try? await Task.sleep(for: .seconds(ResultClock.step))
                guard !Task.isCancelled else { return }
                clock.passes(ResultClock.step, isHidden: isTyping)
            }
            putAway(line: new.id)
        }
        return new.id
    }

    /// Takes the line away: its time is up, it was dismissed, something else is said, or you went to another tab.
    func putAway() {
        guard let gone = line else { return }
        going?.cancel()
        going = nil
        line = nil
        gone.letGo()
    }

    /// Inglenook is locking: the line goes, and nothing it held stays in memory.
    func forget() {
        putAway()
        last = nil
    }

    /// For Undo on the line itself.
    func usedUndo() { last = nil }

    /// "Undo", said in Ask: takes back the last tap that has one.
    /// - Parameter date: when something else was last done, which "undo" means if it came later.
    /// - Returns: what the line said, or nil when there is nothing to take back.
    func takeBackLast(after date: Date?) -> String? {
        guard let step = last, Date().timeIntervalSince(step.at) <= AppModel.undoWindow, step.at > date ?? .distantPast else { return nil }
        forget()
        step.undo()
        return step.words
    }

    /// The same, if it is still this one.
    func putAway(line id: UUID) {
        if line?.id == id { putAway() }
    }

    /// The same, if it is this screen's own.
    func putAway(from screen: UUID) {
        if line?.screen == screen { putAway() }
    }
}

/// Room at the foot of the screen for the line, while there is one of its own to show.
private struct ShowsLine: ViewModifier {
    /// Nil for what any screen shows.
    var screen: UUID?
    /// For a screen's own line: how to take it back as things stand now, or nil once there is nothing to.
    var ownUndo: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Never while something is being typed: the field may be at the foot of the screen too.
    private var line: ResultDesk.Line? {
        guard !ResultDesk.shared.isTyping, let line = ResultDesk.shared.line, line.screen == screen else { return nil }
        return line
    }

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom) {
                if let line {
                    ResultBar(line: line, undo: screen == nil ? line.undo : ownUndo)
                        .padding(.horizontal)
                        .padding(.bottom, 8)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.default, value: line?.id)
    }
}

private struct ResultBar: View {
    let line: ResultDesk.Line
    let undo: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        layout {
            Label {
                Text(line.words)
            } icon: {
                Image(systemName: line.isProblem ? "exclamationmark.octagon" : "checkmark.circle")
                    .foregroundStyle(line.isProblem ? Brand.danger : Brand.tileInk)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("result.text")
            HStack(spacing: 4) {
                if let undo {
                    Button("Undo") {
                        ResultDesk.shared.putAway()
                        ResultDesk.shared.usedUndo()
                        undo()
                    }
                    .buttonStyle(.borderless)
                    .tint(Brand.tileInk)
                    .frame(minWidth: 44, minHeight: 44)
                }
                Button {
                    ResultDesk.shared.putAway()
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
        // Solid, and in the look's own tint. On glass, Undo and the words took on the colour of whatever was behind them.
        .background(Brand.tileWash, in: .rect(cornerRadius: 22))
    }
}

/// A screen's own message, said through the same desk.
private struct ResultBanner: ViewModifier {
    @Binding var message: String?
    let problem: Bool
    let undo: (() -> Void)?
    @State private var screen = UUID()

    func body(content: Content) -> some View {
        content
            .showsLine(of: screen, undo: undo)
            .onChange(of: message, initial: true) { _, new in
                guard let new else { return ResultDesk.shared.putAway(from: screen) }
                ResultDesk.shared.say(new, on: screen, isProblem: problem, undo: undo) {
                    // Only its own words: the next message may be there already.
                    if message == new { message = nil }
                }
            }
    }
}

extension View {
    /// Shows `message` at the foot of the screen until it goes by itself, is dismissed or is replaced.
    func resultBanner(_ message: Binding<String?>, problem: Bool = false, undo: (() -> Void)? = nil) -> some View {
        modifier(ResultBanner(message: message, problem: problem, undo: undo))
    }

    /// Shows what this screen itself said to `ResultDesk`, where `resultBanner` won't do.
    func showsLine(of screen: UUID, undo: (() -> Void)?) -> some View { modifier(ShowsLine(screen: screen, ownUndo: undo)) }

    /// Shows what was just added, ticked off or deleted, with Undo. For a screen with rows or forms that do. Once for
    /// each screen, or it shows twice.
    func saysWhatHappened() -> some View { modifier(ShowsLine()) }
}
