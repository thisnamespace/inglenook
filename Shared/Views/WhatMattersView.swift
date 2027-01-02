import InglenookCore
import SwiftUI

// What matters most (agreed 1 Jan 2027). Up to
// three features, in the order they are picked, which come straight after the day on Home. Kept in `HomeLayout`, on this
// device only, and listed in What Inglenook knows (rule 6). Everyday and Family keep their own order.

struct WhatMattersView: View {
    var body: some View {
        List { WhatMattersSections { EmptyView() } }
            .pushedTitle("What matters most")
            .lookPage()
    }
}

/// What is picked, something of the page's own, then the rest to pick from. The set-up asks with the same.
struct WhatMattersSections<Between: View>: View {
    @Environment(AppModel.self) private var model
    @ViewBuilder let between: Between

    var body: some View {
        let picks = model.vault.homeLayout.picks, isFull = picks.count >= HomeLayout.mostPicks
        Group {
            Section {
                if picks.isEmpty {
                    Text("Nothing picked yet").foregroundStyle(Brand.inkMuted)
                } else {
                    ForEach(Array(picks.enumerated()), id: \.element) { index, place in
                        row(place, number: index + 1, isOn: true, isFull: false)
                    }
                }
            } header: {
                SectionHeader("First on your Home")
            } footer: {
                FooterText(isFull ? "That's all three. Tap one to take it out." : "Pick up to three. They come after your day, in the order you pick them.")
            }
            .lookRows()
            between
            ForEach(PlaceGroup.allCases) { group in
                let places = group.places.filter { $0.isOffered(by: model) && !picks.contains($0) }
                if !places.isEmpty {
                    Section {
                        ForEach(places) { place in row(place, number: nil, isOn: false, isFull: isFull) }
                    } header: {
                        SectionHeader(group.title)
                    }
                    .lookRows()
                }
            }
        }
    }

    private func row(_ place: FeaturePlace, number: Int?, isOn: Bool, isFull: Bool) -> some View {
        Button {
            withAnimation { model.update { $0.homeLayout.togglePick(place) } }
        } label: {
            HStack(spacing: 12) {
                PlaceRow(place.title, value: number.map(String.init), systemImage: place.systemImage)
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isOn ? Brand.tileInk : Brand.inkMuted)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(number.map { "\(place.title), number \($0)" } ?? place.title)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(isOn ? "Takes it out" : "Puts it first on Home")
        .accessibilityIdentifier("matters-\(place.rawValue)")
        // Last, so VoiceOver says it can't be picked too: put before the words above, only the row looked it.
        .disabled(isFull)
    }
}

/// What matters most, on Home under the day. To do is the card where each can be ticked. The rest open their page, or the
/// list Home has for it.
struct HomePicks: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door
    let picks: [FeaturePlace]
    let context: HomeCardContext
    @Binding var problem: String?

    var body: some View {
        if !picks.isEmpty {
            HStack {
                Text("First for you")
                    .font(.headline)
                    .foregroundStyle(Color.primary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                Button("Change") { door.page = .matters }
                    .font(.subheadline)
                    .foregroundStyle(Brand.tileInk)
                    .buttonStyle(.plain)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                    .accessibilityHint("Picks what comes first on Home")
                    .accessibilityIdentifier("home-picks-change")
            }
            .padding(.horizontal, 4)
            .padding(.bottom, -8)
            ForEach(picks) { place in
                if place == .toDo {
                    HomeCardView(id: .part(.toDos), card: nil, context: context, problem: $problem)
                } else {
                    Button { open(place) } label: {
                        HomeDoorLabel(title: place.title, line: model.homeLine(of: place, now: context.now), systemImage: place.systemImage)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home-pick-\(place.rawValue)")
                }
            }
        }
    }

    private func open(_ place: FeaturePlace) {
        switch place {
        case .shopping: context.show(.shoppingList)
        case .bills: context.show(.bills)
        case .meals: context.show(.meals)
        default: door.page = .place(place)
        }
    }
}
