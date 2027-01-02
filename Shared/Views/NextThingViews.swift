import InglenookCore
import SwiftUI

// One new thing at a time on Home (agreed 1 Jan 2027). What is offered, when and how often is `NextThing.swift`, in
// InglenookCore.

struct HomeNextThingCard: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door
    let card: HomeCard?
    let now: Date

    var body: some View {
        if let thing = model.nextThing(now: now) {
            HomeNoteCard(card, title: thing.title, lines: [HomeNoteLine(words: thing.line)], identifier: "home-next-thing",
                         also: [HomeNoteChoice("No thanks", "xmark") { model.update { $0.nextThings.answer(.no) } }]) {
                let guide = thing.opensGuide ? thing.place.flatMap { model.guide(for: $0) } : nil
                Button(guide == nil ? "Show me" : "Set it up with me") { open(thing, guide: guide) }
                    .accessibilityIdentifier("home-next-thing-open")
            }
        }
    }

    /// The card goes as it is answered, so what opens hangs from Home.
    private func open(_ thing: NextThing, guide: SetupGuide?) {
        model.update { $0.nextThings.answer(.yes) }
        if let guide {
            door.guide = guide
        } else if let place = thing.place {
            door.page = .place(place)
        } else {
            door.page = thing == .pastConversations ? .pastConversations : .outside
        }
    }
}

/// What Inglenook knows: what was offered and what was said, on this device only (rule 6).
struct NextThingsKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let lines = model.vault.nextThings.listings
        if !lines.isEmpty {
            Section {
                ForEach(lines, id: \.self) { Text($0) }
                DangerButton("Clear") { model.update { $0.nextThings.clear(now: Date()) } }
                    .accessibilityHint("Inglenook may offer these again")
            } header: {
                SectionHeader(HomeAside.nextThing.title)
            } footer: {
                FooterText("What Home offered you, on this device only. None is offered twice unless you clear this.")
            }
            .lookRows()
        }
    }
}
