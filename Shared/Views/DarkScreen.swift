#if os(iOS)
import SwiftUI

/// The dark screen while a conversation or Sit with me goes on: mostly black, which costs almost nothing on an
/// OLED screen. What it says sits in the middle while it fits, and scrolls when it doesn't, so that at the
/// largest text no button is cut off. A touch anywhere brings the screen back.
struct DarkScreen<Content: View>: View {
    let wake: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 24) { content }
                    .multilineTextAlignment(.center)
                    .padding()
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: wake)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { Color.black.ignoresSafeArea().accessibilityHidden(true) }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }
}

/// The button on it that ends what is going on.
struct DarkScreenStop: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
        }
        .buttonStyle(.borderedProminent)
        .tint(.red)
    }
}
#endif
