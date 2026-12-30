import InglenookCore
import SwiftUI

/// On an event's own screen: what the family sees in its place, or the way to choose it (`FamilyCover`).
struct ShowFamilyAsSection: View {
    @Environment(AppModel.self) private var model
    let event: FamilyEvent
    /// What was just done. The event this screen opened on may have another identifier once it is in a private calendar.
    @State private var done: String?

    var body: some View {
        let cover = model.vault.daysThatMatter.covers.cover(for: event)
        if cover != nil || done != nil || model.mayCover(event) {
            Section {
                if let done { NoticeRow(done, kind: .done) }
                if cover != nil || done == nil {
                    NavigationLink { ShowFamilyAsView(event: event) { done = $0 } } label: {
                        ValueRow("Show the family as", value: cover?.words ?? "Not set")
                    }
                    .accessibilityIdentifier("show-family-as")
                }
            } footer: {
                if let cover {
                    FooterText("The family sees \u{201C}\(cover.words)\u{201D} at this time, and nothing else about it.")
                }
            }
            .lookRows()
        }
    }
}

/// Chooses what the family sees: Doctor, Appointment, Busy or your own words, in the calendar you share with them. It
/// shows exactly what they will see before anything is written, and writes only on the tap (rule 4).
struct ShowFamilyAsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let event: FamilyEvent
    let onDone: (String) -> Void
    @State private var picked = CoverName.doctor
    @State private var own = ""
    @State private var calendarID = ""
    @State private var problem: String?
    @State private var working = false
    @State private var confirmingRemove = false
    /// Read from what is kept once, as the screen opens.
    @State private var opened = false

    private var cover: FamilyCover? { model.vault.daysThatMatter.covers.cover(for: event) }
    private var isOwn: Bool { if case .own = picked { true } else { false } }
    private var name: CoverName { isOwn ? .own(own) : picked }
    private var isPrivate: Bool { model.vault.onlyMe.isPrivate(event) }

    var body: some View {
        let calendars = model.familyCalendarChoices
        Form {
            Section {
                Picker("They see", selection: $picked) {
                    ForEach(CoverName.choices, id: \.self) { Text($0.words).tag($0) }
                    Text("My own words").tag(CoverName.own(""))
                }
                .pickerStyle(.inline)
                .labelsHidden()
                if isOwn {
                    TextField("Such as Out for an hour", text: $own)
                        .accessibilityLabel("Your own words")
                        .accessibilityIdentifier("cover-words")
                }
            } header: {
                SectionHeader("The family sees")
            }
            .lookRows()

            if cover == nil {
                Section {
                    if calendars.isEmpty {
                        NoticeRow("There's no other calendar Inglenook can put it in.", kind: .warning)
                    } else {
                        Picker("In", selection: $calendarID) {
                            Text("Choose one").tag("")
                            ForEach(calendars) { Text($0.title).tag($0.id) }
                        }
                    }
                } footer: {
                    FooterText("The calendar your family already shares, remembered for next time. Anyone you share it with in Apple's Calendar sees it. Inglenook can't tell who that is.")
                }
                .lookRows()
            }

            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name.words.isEmpty ? "Your own words" : name.words).font(.headline)
                    Text(when).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            } header: {
                SectionHeader("Exactly what they get")
            } footer: {
                FooterText(explanation)
            }
            .lookRows()

            Section {
                if let problem { NoticeRow(problem, kind: .problem) }
                Button(cover == nil ? "Show them this" : "Change the words") { save() }
                    .disabled(working || (cover == nil && calendarID.isEmpty) || name.words.isEmpty || cover?.words == name.words)
                    .accessibilityIdentifier("cover-save")
                if cover != nil {
                    Button("Take it off their calendar", role: .destructive) { confirmingRemove = true }
                }
            } footer: {
                if cover == nil, model.eventRepeats(id: event.id) { FooterText("It repeats. Only this day is shown to them.") }
            }
            .lookRows()
        }
        .pushedTitle("Show the family as")
        .lookPage()
        .confirmationDialog("Take \u{201C}\(cover?.words ?? "")\u{201D} off the family's calendar?", isPresented: $confirmingRemove, titleVisibility: .visible) {
            Button("Take it off", role: .destructive) { remove() }
        } message: {
            Text("Your own event stays as it is, Only me.")
        }
        .onAppear(perform: open)
    }

    private var when: String {
        let day = event.start.formatted(.dateTime.weekday(.wide).day().month(.wide))
        guard !event.isAllDay else { return day + ", all day" }
        return day + ", " + event.start.formatted(.dateTime.hour().minute()) + " to " + event.end.formatted(.dateTime.hour().minute())
    }

    private var explanation: String {
        var words = "A name and a time. Never the real title, the place, the notes or a link back. If yours moves, theirs moves with it when Inglenook is next open."
        if cover == nil, !isPrivate {
            words += " Yours goes into a calendar that is Only me first."
            if !event.calendarTitle.isEmpty { words += " Anyone you share \(event.calendarTitle) with may have seen it already." }
        }
        return words
    }

    private func open() {
        guard !opened else { return }
        opened = true
        calendarID = model.familyCalendar?.id ?? ""
        guard let cover else { return }
        let kept = CoverName(words: cover.words)
        if case .own(let words) = kept {
            own = words
            picked = .own("")
        } else {
            picked = kept
        }
    }

    private func save() {
        problem = nil
        working = true
        Task {
            defer { working = false }
            do {
                if let cover {
                    onDone(try await model.renameCover(cover, to: name, for: event))
                } else {
                    onDone(try await model.showFamily(event, as: name, in: calendarID))
                }
                dismiss()
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    private func remove() {
        guard let cover else { return }
        working = true
        Task {
            onDone(await model.removeCover(cover))
            working = false
            dismiss()
        }
    }
}

/// On Home: what the family sees no longer matches, with what to do about it. A delete always waits for this tap.
struct CoverAskRows: View {
    @Environment(AppModel.self) private var model
    let ask: CoverAsk
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(question).fixedSize(horizontal: false, vertical: true)
            if let problem { NoticeRow(problem, kind: .problem) }
            ConfirmSkipButtons(confirmTitle: confirm, onConfirm: {
                Task {
                    let said = await model.answerCover(ask)
                    if model.dayDesk.asks.contains(ask) { problem = said }
                }
            }, onSkip: { model.leaveCover(ask) })
        }
        .padding(.vertical, 6)
    }

    private var confirm: LocalizedStringKey {
        switch ask.kind {
        case .move: "Move theirs"
        case .remove: "Take it off"
        }
    }

    private var question: String {
        let words = "\u{201C}\(ask.cover.words)\u{201D}"
        switch ask.kind {
        case .remove:
            return "The family still sees \(words) on \(day(ask.cover.start)), but yours has gone or isn't Only me any more. Take theirs off?"
        case .move(let start, _, let isAllDay):
            let time = isAllDay ? "" : " at " + start.formatted(.dateTime.hour().minute())
            return "Yours is now on \(day(start))\(time), and \(words) in the family's calendar is somewhere else. Move theirs to match?"
        }
    }

    private func day(_ date: Date) -> String { date.formatted(.dateTime.weekday(.wide).day().month(.wide)) }
}

/// What Inglenook knows, Days that matter: each choice kept, to change or delete (rule 6). The real event's title is
/// never here: only what the family sees.
struct DaysKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let days = model.vault.daysThatMatter
        if days != .none {
            // Times and switches for this phone, changed or put back on their own screen.
            if days.evening != .standard || days.morningButton {
                Section {
                    NavigationLink { EveningsView() } label: {
                        ValueRow("Mornings and evenings", value: "Quiet from \(CheckInText.clock(days.evening.quietFrom))")
                    }
                }
                .lookRows()
            }
        }
        if days.sitter != .empty {
            Section {
                NavigationLink { SitterSheetView() } label: { Text("Sitter's sheet") }
            } footer: {
                FooterText("Bedtime, meals and snacks for each child, and who to call.")
            }
            .lookRows()
        }
        if !days.sorted.isEmpty {
            Section {
                ValueRow("Occasions marked Sorted", value: "\(days.sorted.count)")
                Button("Clear", role: .destructive) { model.update { $0.daysThatMatter.forgetSorted() } }
            } footer: {
                FooterText("Which ones not to say again, never what they are. Each goes after its day.")
            }
            .lookRows()
        }
        if days.familyCalendar != nil || !days.covers.items.isEmpty {
            Section {
                if days.familyCalendar != nil {
                    HStack {
                        ValueRow("The family's calendar", value: model.familyCalendar?.title ?? "Not on this device")
                        Button("Forget") { model.update { $0.daysThatMatter.familyCalendar = nil } }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Forget the family's calendar")
                    }
                }
                ForEach(days.covers.items) { cover in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("The family sees \u{201C}\(cover.words)\u{201D}")
                        Text(cover.start.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.footnote).foregroundStyle(Brand.inkMuted)
                        Button("Forget", role: .destructive) { model.forgetCover(cover) }
                            .buttonStyle(.borderless)
                            .accessibilityHint("Both events stay as they are, and theirs no longer moves with yours")
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                SectionHeader("Days that matter")
            } footer: {
                FooterText("Which calendar your family shares, and which of your events they see as something else. Inglenook keeps which event stands in for which, and never the real one's title, place or notes.")
            }
            .lookRows()
        }
    }
}
