import InglenookCore
import SwiftUI

// The day on Home (Michael, 30 Dec 2026): one card, a row for each thing, with what belongs to it inside its own row.
// The kit and the form are ticked there, dinner is swapped there, and each answers at once with Undo.

/// What has been ticked into the bag, for every window. In memory only, as numbers that mean nothing to anyone
/// (`KitTicks`), so it lasts through a lock.
@MainActor
@Observable
final class HomeKit {
    static let shared = HomeKit()
    var ticks = KitTicks()
}

/// The rows of a day, with a line between them.
struct HomeDayCard: View {
    let rows: [HomeDayRow]
    /// The day they are on, which isn't always today.
    let day: Date
    let now: Date
    /// Names a day that isn't today.
    var heading: String?
    let open: (FamilyEvent) -> Void
    let openDinner: () -> Void
    @ScaledMetric(relativeTo: .body) private var timeWidth: CGFloat = 52
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let heading {
                Text(heading).font(.subheadline.weight(.semibold)).foregroundStyle(Brand.tileInk)
                    .padding(.horizontal, 16).padding(.top, 12)
                    .accessibilityAddTraits(.isHeader)
            }
            ForEach(rows) { row in
                if row.id != rows.first?.id { Divider().padding(.leading, typeSize.isAccessibilitySize ? 16 : timeWidth + 28) }
                switch row {
                case .event(let event, let needs, let taking):
                    HomeEventRow(event: event, needs: needs, taking: taking, day: day, now: now, timeWidth: timeWidth) { open(event) }
                case .dinner(let dinner):
                    HomeDinnerRow(dinner: dinner, now: now, timeWidth: timeWidth, open: openDinner)
                }
            }
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Surface.card, in: .rect(cornerRadius: 16))
    }
}

/// A time or a symbol, what it is, and something at the end. One under the other at the largest text.
private struct HomeRowLayout<Lead: View, Words: View, End: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let timeWidth: CGFloat
    @ViewBuilder let lead: Lead
    @ViewBuilder let words: Words
    @ViewBuilder let end: End

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    lead
                    words
                    end
                }
            } else {
                HStack(alignment: .top, spacing: 12) {
                    lead.frame(width: timeWidth, alignment: .leading)
                    words
                    end
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct HomeEventRow: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door
    let event: FamilyEvent
    let needs: [HomeDayNeed]
    let taking: String?
    let day: Date
    let now: Date
    let timeWidth: CGFloat
    let open: () -> Void

    private struct Line: Identifiable {
        let words: String
        var warns = false
        var id: String { words }
    }

    private func clock(_ date: Date) -> String { date.formatted(.dateTime.hour().minute()) }
    private var isOn: Bool { !event.isAllDay && event.start <= now && event.end > now }

    /// What there is to know, under the name: a word on how it stands, who is taking them, a clash, and when to leave.
    private var lines: [Line] {
        var lines: [Line] = []
        if event.cancelled { lines.append(Line(words: "Cancelled")) } else if event.declined { lines.append(Line(words: "You said no")) }
        if isOn { lines.append(Line(words: "On until \(clock(event.end))")) }
        if let taking { lines.append(Line(words: taking)) }
        if let clash = EventRowStyle.shortClashLine(for: event, in: model.clashes) { lines.append(Line(words: clash, warns: true)) }
        if event.start > now, let leave = model.leaveByLine(for: event) { lines.append(Line(words: leave)) }
        return lines
    }

    /// The whole row, for VoiceOver.
    private func spoken(_ time: String, _ names: String?, _ lines: [Line]) -> String {
        let first: [String] = [time, event.title] + (names.map { [$0] } ?? [])
        return (first + lines.map(\.words)).joined(separator: ", ")
    }

    var body: some View {
        let time = event.isAllDay ? "All day" : EventDayTime.on(day, for: event, calendar: .current).words(range: false, time: clock)
        let lines = lines
        let names = model.vault.people.isEmpty || event.people.isEmpty ? nil : EventRowStyle.names(for: event)
        HomeRowLayout(timeWidth: timeWidth) {
            Text(time).monospacedDigit().foregroundStyle(Brand.inkMuted).padding(.top, 9).accessibilityHidden(true)
        } words: {
            VStack(alignment: .leading, spacing: 0) {
                Button(action: open) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.title).fontWeight(.semibold).strikethrough(event.cancelled)
                        ForEach(lines) { line in
                            if line.warns {
                                Label(line.words, systemImage: "exclamationmark.triangle.fill")
                                    .font(.subheadline)
                                    .foregroundStyle(Brand.emberInk)
                            } else {
                                Text(line.words).font(.subheadline).foregroundStyle(Brand.inkMuted)
                            }
                        }
                    }
                    .foregroundStyle(Color.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    // The space round the words is part of the button, so there are 44 points to tap.
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(spoken(time, names, lines))
                .accessibilityHint("Opens it")
                .accessibilityIdentifier("home-event")
                if !needs.isEmpty { kit }
            }
        } end: {
            if names != nil {
                PersonAvatar(person: event.person, slot: EventRowStyle.colourSlot(for: event.person, among: model.vault.people), isSmall: true)
                    .padding(.top, 5)
            }
        }
    }

    /// Side by side where they fit.
    private var kit: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { ForEach(needs) { tick($0) } }
            VStack(alignment: .leading, spacing: 0) { ForEach(needs) { tick($0) } }
        }
    }

    private func tick(_ need: HomeDayNeed) -> some View {
        let isIn = HomeKit.shared.ticks.isIn(need)
        return Button {
            HomeKit.shared.ticks.set(need, !isIn)
            door.done = isIn ? nil : HomeDone(words: "Done: \(need.name)") { HomeKit.shared.ticks.set(need, false) }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isIn ? "checkmark.circle.fill" : "circle")
                    .imageScale(.large)
                    .foregroundStyle(isIn ? AnyShapeStyle(.tint) : AnyShapeStyle(Brand.inkMuted))
                Text(need.name).foregroundStyle(Color.primary).multilineTextAlignment(.leading)
            }
            .font(.subheadline)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(trigger: isIn) { _, now in now ? .success : nil }
        .accessibilityLabel(need.name)
        .accessibilityValue(isIn ? "Done" : "Not done")
        .accessibilityAddTraits(.isToggle)
        .accessibilityIdentifier("home-need")
    }
}

/// Tonight's dinner, where it comes in the day.
private struct HomeDinnerRow: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door
    let dinner: HomeDinner
    let now: Date
    let timeWidth: CGFloat
    let open: () -> Void
    /// What has been swapped away already, so another tap is another dinner.
    @State private var passed: Set<String> = []
    @State private var swaps = 0

    var body: some View {
        HomeRowLayout(timeWidth: timeWidth) {
            Image(systemName: "fork.knife").foregroundStyle(Brand.inkMuted).padding(.top, 10).accessibilityHidden(true)
        } words: {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(dinner.title).fontWeight(.semibold).foregroundStyle(Color.primary)
                    if let note = dinner.note { Text(note).font(.subheadline).foregroundStyle(Brand.inkMuted) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(["Dinner tonight", dinner.title, dinner.note].compactMap { $0 }.joined(separator: ", "))
            .accessibilityHint("Opens the week's meals")
            .accessibilityIdentifier("home-dinner")
        } end: {
            if dinner.canSwap {
                Button(action: swap) {
                    Text("Swap").foregroundStyle(Brand.tileInk).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Puts another of your dinners in its place")
                .accessibilityIdentifier("home-swap")
            }
        }
        .sensoryFeedback(.success, trigger: swaps)
        .homeMenu(HomeCard(.part(.meals), .now, when: .today, reason: "It is what you planned for tonight."))
    }

    /// At once, with Undo. With nothing else saved that fits, Meals opens to choose there.
    private func swap() {
        guard let done = model.swapTonightsDinner(passing: passed) else { return open() }
        passed.insert(done.picked)
        swaps += 1
        let words = "\(done.swap.new) tonight, not \(done.swap.old)." + (done.needsLabels ? " " + EatWords.readLabels : "")
        door.done = HomeDone(words: words) { [model] in model.takeBack(done.swap) }
    }
}
