import SwiftUI

// The one way out of a screen (Michael, 30 Dec 2026: "Ease of use should be paramount"). It is at the top
// left, always in view and never turned off, and it is made here and nowhere else (`WayOutTests`):
//   Back on a page you went forward to, Close on a sheet with nothing to lose, and Cancel on a form, which
//   asks before it drops what was typed.
// Top right is only for what the screen is for: Save, Add, Send (`saveButton`).

/// How a screen is left.
enum WayOut {
    /// To the screen before, named. For one iOS draws no Back on, such as the conversation on an iPhone.
    case back(String)
    /// A sheet with nothing to lose.
    case close
    /// A form in a sheet. With something typed or changed it asks first.
    case cancel(hasChanges: Bool)
    /// A form on a pushed page: iOS's own Back until something is changed, then Cancel in its place, which
    /// asks. Back would drop what was typed without a word.
    case page(hasChanges: Bool)
    /// A sheet that asks something, where leaving is an answer: "Don't send", "Not now".
    case answer(String)

    var hasChanges: Bool {
        switch self {
        case .cancel(let changed), .page(let changed): changed
        case .back, .close, .answer: false
        }
    }

    fileprivate var isPage: Bool { if case .page = self { true } else { false } }
    fileprivate var isShown: Bool { !isPage || hasChanges }

    fileprivate var placement: ToolbarItemPlacement {
        guard case .back = self else { return .cancellationAction }
        #if os(iOS)
        return .topBarLeading
        #else
        return .navigation
        #endif
    }
}

private struct HasOneWayOut: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    let way: WayOut?
    let holdsSwipe: Bool
    let leave: (() -> Void)?
    @State private var isAsking = false

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(way?.isPage == true && hasChanges)
            .interactiveDismissDisabled(holdsSwipe || hasChanges)
            .toolbar {
                if let way, way.isShown {
                    ToolbarItem(placement: way.placement) { button(way).accessibilityIdentifier("way-out") }
                }
            }
            // An alert, not a dialog: on an iPhone a dialog has no Keep editing.
            .alert("Discard what you changed?", isPresented: $isAsking) {
                Button("Keep editing", role: .cancel) {}
                Button("Discard changes", role: .destructive, action: go)
            }
    }

    private var hasChanges: Bool { way?.hasChanges == true }

    @ViewBuilder private func button(_ way: WayOut) -> some View {
        switch way {
        case .back(let title):
            Button(action: go) { Label(title, systemImage: "chevron.backward").labelStyle(.titleAndIcon) }
                .accessibilityLabel("Back to \(title)")
        case .close:
            // The system's close button, as in Apple's own sheets.
            Button(role: .close, action: go).accessibilityLabel("Close")
        case .cancel(let changed), .page(let changed):
            Button("Cancel") { if changed { isAsking = true } else { go() } }
        case .answer(let title):
            Button(title, action: go)
        }
    }

    private func go() {
        if let leave { leave() } else { dismiss() }
    }
}

/// A form with no copy of how it opened: what is in it as it opens is remembered here. The first moment is
/// left for what a form fills in by itself, such as everyone being ticked, which nobody typed.
private struct AsksAboutWhatWasTyped: ViewModifier {
    let typed: [AnyHashable]
    let onAPage: Bool
    @State private var opened: [AnyHashable]?
    @State private var hasSettled = false

    private var hasChanges: Bool { hasSettled && opened != typed }

    func body(content: Content) -> some View {
        content
            .wayOut(onAPage ? .page(hasChanges: hasChanges) : .cancel(hasChanges: hasChanges))
            .onChange(of: typed, initial: true) { _, now in if !hasSettled { opened = now } }
            .task {
                guard !hasSettled else { return }
                try? await Task.sleep(for: .milliseconds(300))
                hasSettled = true
            }
    }
}

private struct HasASaveButton: ViewModifier {
    let title: String
    let missing: String?
    let isShown: Bool
    let identifier: String
    let action: () -> Void
    @State private var saysWhat = false
    /// Held as it was when tapped, so the words don't change as the alert goes.
    @State private var said = ""

    func body(content: Content) -> some View {
        content
            .toolbar {
                if isShown {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(title) {
                            if let missing {
                                said = missing
                                saysWhat = true
                            } else {
                                action()
                            }
                        }
                        .accessibilityIdentifier(identifier)
                    }
                }
            }
            .alert(said, isPresented: $saysWhat) { Button("OK", role: .cancel) {} }
    }
}

extension View {
    /// The screen's one way out, at the top left. Put it on what is inside the navigation stack.
    /// - Parameters:
    ///   - way: nil where the screen has one already, such as a page with iOS's own Back, or needs none.
    ///   - holdsSwipe: a swipe down does nothing, though nothing was typed: something would be lost by it.
    ///   - leave: what leaving does. Nil puts the screen away.
    func wayOut(_ way: WayOut?, holdsSwipe: Bool = false, leave: (() -> Void)? = nil) -> some View {
        modifier(HasOneWayOut(way: way, holdsSwipe: holdsSwipe, leave: leave))
    }

    /// Cancel on a form, which asks once anything named here is not as it was when the form opened.
    /// - Parameter onAPage: it is pushed and not a sheet, so it has iOS's own Back until then.
    func wayOut(askingAbout typed: AnyHashable..., onAPage: Bool = false) -> some View {
        modifier(AsksAboutWhatWasTyped(typed: typed, onAPage: onAPage))
    }

    /// What a form is for, at the top right: Save, or Add. It is always on. With something missing a tap says
    /// what, in words from `WhatIsMissing`, and nothing is saved.
    /// - Parameter isShown: false while there is nothing to save at all, such as once it is done.
    func saveButton(_ title: String = "Save", missing: String?, isShown: Bool = true, identifier: String = "form-save",
                    action: @escaping () -> Void) -> some View {
        modifier(HasASaveButton(title: title, missing: missing, isShown: isShown, identifier: identifier, action: action))
    }
}
