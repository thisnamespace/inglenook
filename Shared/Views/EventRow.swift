import InglenookCore
import SwiftUI

/// One event, laid out as Mail lays out a message (docs/design/components/EventRow.md): the
/// person's avatar on the left, the title with the time and a chevron on the right, then whose it
/// is, a clash said in words, and on Now how long until it starts. Ask and Now use it; Today and
/// the Board use `DayEventLine`, below.
struct EventRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let event: FamilyEvent
    /// In Ask, where an answer can span the week, the day goes above the time.
    var showsDay = false
    /// "In 25 minutes" or "On now", on Today's own day.
    var countdown: String?
    /// Opens the event in a sheet. Nil where the row only shows it, and then it has no chevron.
    var onOpen: (() -> Void)?

    /// The clashes to say on the row. Nil for those of the week Inglenook holds; Today gives its
    /// own for a week it has paged to.
    var clashes: [Clash]?

    private var clash: String? { EventRowStyle.clashLine(for: event, in: clashes ?? model.clashes) }
    private var name: String { EventRowStyle.names(for: event) }
    /// "Leave by 16:35", when Travel times has worked one out, and what is wrong on the way.
    private var leaveBy: String? { model.leaveByLine(for: event) }
    @ScaledMetric(relativeTo: .headline) private var avatarSize: CGFloat = 44
    /// Whose it is only says something once the family has people: before that every row would
    /// carry the same grey disc and the word Everyone.
    private var showsPerson: Bool { !model.vault.people.isEmpty }
    private var onlyMe: Bool { model.vault.onlyMe.isPrivate(event) }
    private var place: String? {
        let text = event.location?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }
    /// Where the lines under the title start: clear of the avatar when there is one.
    private var textInset: CGFloat { showsPerson ? min(avatarSize, 64) + 12 : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            main
            if place != nil {
                // Beside the row's own button, not inside it, so each has its own tap.
                DirectionsMenu(event: event)
                    .padding(.leading, textInset)
            }
        }
    }

    @ViewBuilder private var main: some View {
        if let onOpen {
            Button(action: onOpen) {
                row(chevron: true)
                    .contentShape(Rectangle())
            }
            // A list tints a default button's label; plain keeps the row as text, with the chevron for the tap.
            .buttonStyle(.plain)
            .accessibilityLabel(spoken)
            .accessibilityHint("Opens it")
        } else {
            row(chevron: false)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(spoken)
        }
    }

    private func row(chevron: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            if showsPerson {
                PersonAvatar(person: event.person,
                             slot: EventRowStyle.colourSlot(for: event.person, among: model.vault.people))
            }
            VStack(alignment: .leading, spacing: 2) {
                if typeSize.isAccessibilitySize {
                    // No room for the time beside the title: it goes underneath.
                    Text(event.title).font(.headline)
                    when(alignment: .leading)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(event.title).font(.headline)
                        Spacer(minLength: 0)
                        when(alignment: .trailing)
                        if chevron {
                            Image(systemName: "chevron.forward")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                    }
                }
                if showsPerson {
                    Text(name).font(.subheadline).foregroundStyle(Brand.inkMuted)
                }
                if let place {
                    Text(place).font(.subheadline).foregroundStyle(Brand.inkMuted)
                }
                if let made = model.vault.madeByAI.made(calendarItem: event.id) { AIMark(item: made) }
                if onlyMe { Label("Only me", systemImage: OnlyMeView.systemImage).font(.subheadline).foregroundStyle(Brand.inkMuted) }
                if let clash {
                    // Said in words; the colour and the symbol only support it.
                    Label {
                        Text(clash)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                    }
                    .font(.subheadline)
                    .foregroundStyle(Brand.emberInk)
                }
                if let countdown {
                    Text(countdown).font(.footnote.weight(.semibold))
                }
                if let leaveBy {
                    Label(leaveBy, systemImage: "figure.walk.departure")
                        .font(.footnote.weight(.semibold))
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func when(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            if showsDay {
                Text(event.start, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
            }
            if event.isAllDay {
                Text("All day")
            } else {
                // The device's 12 or 24 hour setting decides the form.
                Text(event.start, format: .dateTime.hour().minute())
                // When it ends, quieter, for anything that ends the same day.
                if event.end > event.start, Calendar.current.isDate(event.end, inSameDayAs: event.start) {
                    Text(event.end, format: .dateTime.hour().minute())
                        .foregroundStyle(Brand.inkMuted)
                }
            }
        }
        .font(.subheadline.monospacedDigit())
    }

    /// What VoiceOver reads, time first as before: "09:00, Swimming, Sam, Clashes with Piano".
    private var spoken: String {
        var parts: [String] = []
        if showsDay { parts.append(event.start.formatted(.dateTime.weekday(.wide).day().month(.wide))) }
        if event.isAllDay {
            parts.append("All day")
        } else if event.end > event.start, Calendar.current.isDate(event.end, inSameDayAs: event.start) {
            parts.append("\(event.start.formatted(.dateTime.hour().minute())) to \(event.end.formatted(.dateTime.hour().minute()))")
        } else {
            parts.append(event.start.formatted(.dateTime.hour().minute()))
        }
        parts.append(event.title)
        if model.vault.madeByAI.made(calendarItem: event.id) != nil { parts.append("Made by AI") }
        if onlyMe { parts.append("Only me") }
        if showsPerson { parts.append(name) }
        if let place { parts.append(place) }
        if let clash { parts.append(clash) }
        if let countdown { parts.append(countdown) }
        if let leaveBy { parts.append(leaveBy) }
        return parts.joined(separator: ", ")
    }
}

/// A family member's disc: their initial on their colour, or the symbol for Everyone. The name is
/// written beside it, so VoiceOver skips the disc.
struct PersonAvatar: View {
    let person: String?
    /// `person-1` to `person-6`, from `EventRowStyle.colourSlot`.
    let slot: Int
    /// On Home's rows, where there is one at the end of each.
    var isSmall = false
    /// Someone who isn't picked, in a row of faces to pick from. The colour fades and the letter doesn't, so it still reads.
    var isFaint = false
    @ScaledMetric(relativeTo: .headline) private var size: CGFloat = 44

    var body: some View {
        // Grows with the text, up to a point, so the title keeps the room at the largest sizes.
        let side = isSmall ? min(size * 0.73, 48) : min(size, 64)
        ZStack {
            Circle().fill(Brand.person(slot).opacity(isFaint ? 0.35 : 1))
            if let initial = EventRowStyle.initial(for: person) {
                Text(initial)
                    .font(.system(size: side * 0.42, weight: .semibold))
            } else {
                Image(systemName: "person.2.fill")
                    .font(.system(size: side * 0.32, weight: .semibold))
            }
        }
        .foregroundStyle(.primary)
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

/// One event in a day, laid out as the Board lays it out: the time in a column of its own, so
/// every title starts at the same place, whose it is as a disc, then the title with the name and
/// anything to know under it. The Board shows it in its wall-sized type, Today in the list's, and the
/// Board as a screen of its own in type to read from across a room.
struct DayEventLine: View {
    enum Scale { case board, list, room }

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let event: FamilyEvent
    let now: Date
    var scale: Scale = .list
    /// The clashes to say. Nil for those of the week Inglenook holds; Today gives its own for a
    /// week it has paged to.
    var clashes: [Clash]?
    /// "Tomorrow" first in what VoiceOver reads, on the Board's tomorrow.
    var tomorrow = false
    /// When it ends, under the start, quieter. Today's list has room for it; the Board keeps to one time.
    var showsEnd = false
    /// Where it is, under the name. The Board leaves it out; Directions are on the opened event.
    var showsPlace = false
    /// "In 25 minutes" or "On now", on Today's own day. The Board says only "On now".
    var countdown: String?
    /// The day the line is shown on. An event over several days shows that day's part of its time:
    /// "Until 10:00" on its last day and "All day" between, never its start on another day.
    var day: Date?
    /// On the docked Board, which is up while Inglenook is locked and the vault is empty: when to leave, and
    /// the family in the order that gives each their colour. Nil for the vault's own.
    var leaveTime: Date?
    var people: [String]?

    @ScaledMetric(relativeTo: .title) private var roomTimeWidth: CGFloat = 108
    @ScaledMetric(relativeTo: .title3) private var boardTimeWidth: CGFloat = 76
    @ScaledMetric(relativeTo: .body) private var listTimeWidth: CGFloat = 60

    /// Whose it is only says something once the family has people, as on every other row.
    private var showsPerson: Bool { scale != .list || !model.vault.people.isEmpty }
    private var name: String { EventRowStyle.names(for: event) }
    private var dayTime: EventDayTime {
        EventDayTime.on(day ?? event.start, for: event, calendar: .current)
    }
    private var time: String {
        dayTime.words(range: false) { $0.formatted(.dateTime.hour().minute()) }
    }
    /// When it ends, for one that starts and ends on the day shown. "Until" already says it.
    private var end: String? {
        guard showsEnd, case .within(let start, let end) = dayTime, end > start else { return nil }
        return end.formatted(.dateTime.hour().minute())
    }
    private var clash: String? { EventRowStyle.clashLine(for: event, in: clashes ?? model.clashes) }
    /// The clash as the row shows it, each other title cut at its first comma or about 24
    /// characters. VoiceOver says `clash`, whole, and the opened event shows it whole.
    private var shortClash: String? { EventRowStyle.shortClashLine(for: event, in: clashes ?? model.clashes) }
    private var leave: String? { leaveTime.map { LeaveByPlanner.label($0, time: CheckInText.time) } ?? model.leaveByLine(for: event) }
    private var place: String? {
        guard showsPlace else { return nil }
        let text = event.location?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }
    private var isOnNow: Bool { !event.isAllDay && event.start <= now && event.end > now }
    /// The line about now: the countdown where there is one, otherwise "On now" while it is.
    private var nowLine: String? { countdown ?? (isOnNow ? "On now" : nil) }

    private var titleFont: Font {
        switch scale {
        case .room: .title
        case .board: .title3
        case .list: .body
        }
    }
    private var timeFont: Font { titleFont }
    private var lineFont: Font {
        switch scale {
        case .room: .title3
        case .board: .body
        case .list: .subheadline
        }
    }
    private var timeWidth: CGFloat {
        switch scale {
        case .room: roomTimeWidth
        case .board: boardTimeWidth
        case .list: listTimeWidth
        }
    }
    /// How far the disc's middle sits above the title's baseline.
    private var discLift: CGFloat {
        switch scale {
        case .room: 9
        case .board: 6
        case .list: 5
        }
    }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                // No room for the time beside the title: it goes above, and the name is in words.
                VStack(alignment: .leading, spacing: 2) {
                    times
                    details
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    times.frame(width: timeWidth, alignment: .leading)
                    if showsPerson {
                        DayEventDisc(person: event.person, scale: scale, people: people)
                            .alignmentGuide(.firstTextBaseline) { [discLift] disc in disc[VerticalAlignment.center] + discLift }
                    }
                    details
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var times: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(time)
            if let end {
                Text(end).font(lineFont.monospacedDigit())
            }
        }
        .font(timeFont.monospacedDigit())
        .foregroundStyle(Brand.inkMuted)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(event.title).font(titleFont)
            if showsPerson {
                Text(name).font(lineFont).foregroundStyle(Brand.inkMuted)
            }
            if let place {
                Text(place).font(lineFont).foregroundStyle(Brand.inkMuted)
            }
            if let nowLine {
                Text(nowLine).font(lineFont.weight(.semibold))
            }
            if let clash {
                // Said in words; the colour and the symbol only support it.
                note(shortClash ?? clash, symbol: "exclamationmark.triangle.fill")
                    .font(lineFont)
                    .foregroundStyle(Brand.emberInk)
            }
            if let leave {
                note(leave, symbol: "figure.walk.departure")
                    .font(lineFont.weight(.semibold))
            }
        }
    }

    /// A symbol and its words, close together. Not a `Label`: in a list a label's symbol takes a
    /// column of its own, which pushed the words halfway across Today's row.
    private func note(_ text: String, symbol: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol)
            Text(text)
        }
    }

    /// "18:15 to 19:00, Dentist, Sam, Clashes with Piano, Leave by 17:50", with "Tomorrow" first
    /// on the Board's tomorrow. Time first, so each row reads the same way.
    private var spoken: String {
        var parts = tomorrow ? ["Tomorrow"] : []
        parts.append(end.map { "\(time) to \($0)" } ?? time)
        parts.append(event.title)
        if showsPerson { parts.append(name) }
        if let place { parts.append(place) }
        if let nowLine { parts.append(nowLine) }
        if let clash { parts.append(clash) }
        if let leave { parts.append(leave) }
        return parts.joined(separator: ", ")
    }
}

/// A person's colour and initial at the size of a line of the day. The name is written beside
/// it, so VoiceOver skips the disc.
struct DayEventDisc: View {
    @Environment(AppModel.self) private var model
    let person: String?
    var scale: DayEventLine.Scale = .list
    /// Everyone, in the order that gives each their colour. Nil for the vault's own.
    var people: [String]?
    @ScaledMetric(relativeTo: .title) private var roomSize: CGFloat = 42
    @ScaledMetric(relativeTo: .title3) private var boardSize: CGFloat = 30
    @ScaledMetric(relativeTo: .body) private var listSize: CGFloat = 26

    private var size: CGFloat {
        switch scale {
        case .room: roomSize
        case .board: boardSize
        case .list: listSize
        }
    }

    var body: some View {
        ZStack {
            Circle().fill(Brand.person(EventRowStyle.colourSlot(for: person, among: people ?? model.vault.people)))
            if let initial = EventRowStyle.initial(for: person) {
                Text(initial).font(.system(size: size * 0.45, weight: .semibold))
            } else {
                Image(systemName: "person.2.fill").font(.system(size: size * 0.36, weight: .semibold))
            }
        }
        .foregroundStyle(.primary)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
