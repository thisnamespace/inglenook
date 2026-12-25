import InglenookCore
import SwiftUI

/// One event, laid out as Mail lays out a message (docs/design/components/EventRow.md): the
/// person's avatar on the left, the title with the time and a chevron on the right, then whose it
/// is, a clash said in words, and on Today's own day how long until it starts. On Today a tap
/// opens the event to read (`EventDetailView`).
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
    private var name: String { EventRowStyle.name(for: event.person) }
    /// "Leave by 16:35", when Travel times has worked one out.
    private var leaveBy: String? { model.leaveBy(for: event).map { LeaveByPlanner.label($0, calendar: .current) } }
    @ScaledMetric(relativeTo: .headline) private var avatarSize: CGFloat = 44
    /// Whose it is only says something once the family has people: before that every row would
    /// carry the same grey disc and the word Everyone.
    private var showsPerson: Bool { !model.vault.people.isEmpty }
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
    @ScaledMetric(relativeTo: .headline) private var size: CGFloat = 44

    var body: some View {
        // Grows with the text, up to a point, so the title keeps the room at the largest sizes.
        let side = min(size, 64)
        ZStack {
            Circle().fill(Brand.person(slot))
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
