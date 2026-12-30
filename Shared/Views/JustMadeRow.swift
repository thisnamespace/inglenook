import InglenookCore
import SwiftUI

/// What was just added at the person's word, with Undo, over the foot of a screen where the answer is only heard.
/// Gone with the next thing said.
struct JustMadeRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let made = model.justMadeByWord
        if !made.isEmpty {
            // One under the other at the largest text, so the words keep the width.
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Text(made.map(\.summary).joined(separator: " "))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Undo") {
                    Task { for item in made.reversed() { _ = await model.undo(item) } }
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("undo-just-added")
            }
            .font(.subheadline)
            .foregroundStyle(Color.primary)
            .padding(.bottom, 10)
        }
    }
}

extension View {
    /// Says that this screen can be talked to while it is up, so a yes counts only where its question was asked.
    func canBeTalkedTo(_ place: TalkPlaces.Place) -> some View { modifier(CanBeTalkedTo(place: place)) }
}

private struct CanBeTalkedTo: ViewModifier {
    @Environment(AppModel.self) private var model
    /// Held, so that it goes as the one it came as.
    @State private var place: TalkPlaces.Place

    init(place: TalkPlaces.Place) { _place = State(initialValue: place) }

    func body(content: Content) -> some View {
        content
            .onAppear { model.talkPlaces.came(place) }
            .onDisappear { model.talkPlaces.went(place) }
    }
}
