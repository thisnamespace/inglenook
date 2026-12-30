import SwiftUI

/// The one screen: what's next, check-ins that are asking, the rest of the day, then the shopping list and talking to it.
struct GlanceView: View {
    @Environment(PhoneLink.self) private var link

    var body: some View {
        // Drawn again each minute, so the day moves on by itself.
        TimelineView(.everyMinute) { context in
            day(now: context.date)
        }
        .navigationTitle("Inglenook")
    }

    private func day(now: Date) -> some View {
        List {
            if let glance = link.shelf.glance(now: now) {
                next(glance)
                checkIns(now: now)
                rest(glance)
                if let items = link.shelf.shopping(now: now) {
                    NavigationLink {
                        ShoppingView()
                    } label: {
                        Label(items.isEmpty ? "Nothing to buy" : "Shopping, \(items.count)", systemImage: "cart")
                    }
                }
            } else {
                Text(link.shelf.message(now: now) ?? "Nothing to show yet.")
            }
            TalkSection()
        }
    }

    /// The next thing at Titles, times and names, or the counts below that.
    private func next(_ glance: WatchPage.Glance) -> some View {
        Section {
            if let row = glance.rows.first {
                EventRow(row: row, isNext: true)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(glance.line).font(.headline)
                    if let note = glance.note { Text(note) }
                    if let leave = glance.leave { LeaveLabel(words: leave) }
                }
                .accessibilityElement(children: .combine)
                .privacySensitive()
            }
        } header: {
            Text(glance.tomorrow ? "Tomorrow" : "Next")
        }
    }

    private func checkIns(now: Date) -> some View {
        ForEach(link.shelf.checkIns(now: now, calendar: .current)) { checkIn in
            Button {
                link.finish(checkIn)
            } label: {
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: "circle").accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(checkIn.title ?? "Check-in").privacySensitive()
                        Text("Done").font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityLabel("Mark done: \(checkIn.title ?? "Check-in")")
        }
    }

    @ViewBuilder private func rest(_ glance: WatchPage.Glance) -> some View {
        if glance.rows.count > 1 {
            Section {
                ForEach(Array(glance.rows.dropFirst().enumerated()), id: \.offset) { _, row in
                    EventRow(row: row)
                }
                if glance.more > 0 { Text("and \(glance.more) more").foregroundStyle(.secondary) }
            } header: {
                Text(glance.tomorrow ? "Then" : "Later today")
            }
        }
    }
}

/// One event: what, when, whose, and when to leave.
private struct EventRow: View {
    let row: WatchPage.Row
    var isNext = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(row.title).font(isNext ? .headline : .body)
            Text(row.who.map { "\(row.time) · \($0)" } ?? row.time)
                .font(.footnote)
                .foregroundStyle(.secondary)
            if let leave = row.leave { LeaveLabel(words: leave) }
            if row.clashes {
                Label("Clash", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Brand.emberInk)
            }
        }
        .accessibilityElement(children: .combine)
        // Hidden with the wrist down, if that is how the watch is set.
        .privacySensitive()
    }
}

private struct LeaveLabel: View {
    let words: String

    var body: some View {
        Label(words, systemImage: "figure.walk")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Brand.tileInk)
    }
}

/// What is still to buy. A tick waits on the watch until Inglenook on the phone has taken it in.
struct ShoppingView: View {
    @Environment(PhoneLink.self) private var link

    var body: some View {
        let items = link.shelf.shopping(now: Date()) ?? []
        List {
            if items.isEmpty { Text("Nothing to buy.") }
            ForEach(items) { item in
                let isTicked = link.shelf.isTicked(item)
                Button {
                    link.toggle(item)
                } label: {
                    HStack(alignment: .firstTextBaseline) {
                        Image(systemName: isTicked ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(Brand.tileInk)
                            .accessibilityHidden(true)
                        Text(item.name).strikethrough(isTicked).privacySensitive()
                    }
                }
                .accessibilityLabel(item.name)
                .accessibilityValue(isTicked ? "Bought" : "To buy")
            }
        }
        .navigationTitle("Shopping")
    }
}

/// Ask something, or save a note. The watch's own dictation, keyboard or scribble writes the words.
private struct TalkSection: View {
    @Environment(PhoneLink.self) private var link

    var body: some View {
        Section {
            if link.isAsking {
                ProgressView("Asking your iPhone")
            } else if let said = link.said {
                Text(said).privacySensitive()
            }
            TextFieldLink(prompt: Text("What's on tomorrow?")) {
                Label("Ask", systemImage: "mic")
            } onSubmit: { words in
                link.ask(words)
            }
            .disabled(link.isAsking)
            TextFieldLink(prompt: Text("Something to remember")) {
                Label("Save a note", systemImage: "square.and.pencil")
            } onSubmit: { words in
                link.keep(words)
            }
            .disabled(link.isAsking)
        }
    }
}
