import InglenookCore
import SwiftUI

// Learning what works (roadmap 8.9), part of Extra support: what was counted from a check-in's
// history, the one change on offer, a 7 day trial with the counts before and after, a note and a
// planned length on each day, and every day listed in What Inglenook knows (rule 6). Plain code;
// a brain only proposes, when asked, and its change waits for a tap (rules 4 and 12).

/// What Inglenook has counted for one check-in, shown from five days up and always with the
/// count, the one change it offers, and Ask for a suggestion when an AI model may see check-ins.
struct CheckInNoticed: View {
    @Environment(AppModel.self) private var model
    let checkInID: String
    @State private var suggesting = InlineAsk()

    var body: some View {
        // As saved now, so an accepted change shows at once.
        if let checkIn = model.vault.checkIns.first(where: { $0.id == checkInID }) {
            let log = model.vault.checkInLog
            let usual = CheckInPatterns.usualDoneTime(checkIn, log: log, calendar: .current)
            let ask = CheckInPatterns.usualAsk(checkIn, log: log)
            let planned = CheckInPatterns.usualPlanned(checkIn, log: log)
            let suggestion = model.checkInSuggestion(checkIn)
            let canAsk = model.canAskForCheckInSuggestion && model.checkInTrial(checkInID) == nil
            if usual != nil || ask != nil || planned != nil || canAsk {
                Section {
                    if let usual {
                        Text("Usually marked done at about \(CheckInText.clock(usual.minutes)), from \(usual.count) days.")
                    }
                    if let ask {
                        Text("Usually answered on ask \(ask.ask) of the day, from \(ask.count) days.")
                    }
                    if let planned {
                        Text("Usually planned for \(planned.minutes) minutes, from \(planned.count) days.")
                    }
                    if let suggestion, let start = suggestion.start {
                        Text("It first asks at \(CheckInText.clock(checkIn.start)). Asking from \(CheckInText.clock(start)) would be closer to when you do it.")
                        Button("Move the first ask to \(CheckInText.clock(start))") {
                            Task { await model.accept(suggestion) }
                        }
                        Button("Try it for 7 days") {
                            Task { await model.tryFor7Days(suggestion) }
                        }
                        Button("Not now") { model.skip(suggestion) }
                    }
                    if canAsk {
                        Button("Ask for a suggestion") {
                            suggesting.start(CheckInLearning.askPrompt(checkInID: checkIn.id), for: .checkInSuggestions, model: model)
                        }
                        .disabled(suggesting.isWorking)
                        .hosts(suggesting, model: model)
                        .accessibilityHint("Asks your brain. Anything it suggests waits here for you")
                    }
                    InlineAskRows(ask: suggesting)
                } header: {
                    SectionHeader("Noticed")
                } footer: {
                    FooterText(footer(offer: suggestion != nil, canAsk: canAsk))
                }
                .lookRows()
            }
        }
    }

    private func footer(offer: Bool, canAsk: Bool) -> String {
        var text = "Counted on this device from this check-in's history."
        text += offer
            ? " Nothing changes unless you choose it. A trial shows the counts before and after. Not now keeps the offer away for a month."
            : " Nothing changes by itself."
        if canAsk {
            text += " Ask for a suggestion asks \(model.brain(for: .checkInSuggestions).kind.noun), which sees this check-in as far as Settings, Connections allows. Anything it suggests waits here for your tap."
        } else if model.brainAvailable(for: .checkInSuggestions), !model.vault.policy.allows(.write, on: .checkIns) {
            text += " To ask your brain as well, set Check-ins to Read and write in Settings, Connections."
        }
        return text
    }
}

/// A change on its 7 day trial: what is being tried, and once the days are up, the counts before
/// and after with Keep it and Go back.
struct CheckInTrialSection: View {
    @Environment(AppModel.self) private var model
    let checkInID: String

    var body: some View {
        if let trial = model.checkInTrial(checkInID) {
            let over = trial.isOver(now: Date(), calendar: .current)
            Section {
                Text("Trying the \(trial.change.label), in place of \(trial.before.value).")
                Text(CheckInText.trialDays(trial))
                if over {
                    Text(CheckInTrials.sentence(trial, log: model.vault.checkInLog, calendar: .current))
                    Button("Keep it") { model.keep(trial) }
                    Button("Go back to \(trial.before.value)") { Task { await model.goBack(trial) } }
                } else {
                    Button("Go back now") { Task { await model.goBack(trial) } }
                }
            } header: {
                SectionHeader(over ? "Trial ended" : "On a 7 day trial")
            } footer: {
                FooterText(trial.provenance + ". " + (over
                    ? "Both weeks are counted the same way, from this check-in's history."
                    : "When the 7 days are up, Inglenook shows the counts before and after, and you choose."))
            }
            .lookRows()
        }
    }
}

/// One day of a check-in: a note and a planned length, and for a past day, a correction or delete.
struct CheckInDayEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let checkIn: CheckIn
    let entry: CheckInEntry
    @State private var time: Date
    @State private var note: String
    /// Minutes, 0 for none.
    @State private var planned: Int
    @State private var confirmingDiscard = false

    /// A note or planned length that differs from the day's, which Cancel would throw away.
    private var hasChanges: Bool {
        CheckInEntry.cleanNote(note) != entry.note || CheckInEntry.cleanPlanned(planned) != entry.planned
    }

    init(checkIn: CheckIn, entry: CheckInEntry) {
        self.checkIn = checkIn
        self.entry = entry
        let day = CheckInText.date(entry.day) ?? Date()
        let fallback = Calendar.current.date(bySettingHour: checkIn.start / 60, minute: checkIn.start % 60, second: 0,
                                             of: day) ?? day
        _time = State(initialValue: entry.at ?? fallback)
        _note = State(initialValue: entry.note ?? "")
        _planned = State(initialValue: entry.planned ?? 0)
    }

    private var isToday: Bool { entry.day == CheckInPlanner.stamp(Date(), .current) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(CheckInText.entry(entry))
                } footer: {
                    FooterText(CheckInText.provenance(entry))
                }
                .lookRows()
                if model.extraSupport.has(.learning) {
                    Section {
                        TextField("Note, such as what got in the way", text: $note, axis: .vertical)
                        Stepper(planned == 0 ? "No planned length" : "Planned: \(planned) minutes", value: $planned,
                                in: 0...CheckInEntry.longestPlanned, step: 5)
                    } header: {
                        SectionHeader("Note")
                    } footer: {
                        FooterText("Your own words, kept in the vault and listed in Settings, Privacy, What Inglenook knows. A brain sees notes only if you set Check-ins to Everything in Settings, Connections.")
                    }
                    .lookRows()
                }
                if !isToday {
                    Section {
                        DatePicker("Done at", selection: $time, displayedComponents: .hourAndMinute)
                        Button("I did this") { correct(doneAt: onTheDay(time)) }
                    }
                    .lookRows()
                    Section {
                        Button("I missed this") { correct(doneAt: nil) }
                    } footer: {
                        FooterText("Shows as Added later.")
                    }
                    .lookRows()
                    Section {
                        Button("Delete this day", role: .destructive) {
                            model.clearDay(checkIn, day: entry.day)
                            dismiss()
                        }
                    } footer: {
                        FooterText("Deletes its time, asks, note and planned length. Every due day keeps one line, so it stays as Not marked.")
                    }
                    .lookRows()
                }
            }
            .lookPage()
            .navigationTitle(CheckInText.day(entry.day))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    DiscardingCancelButton(hasChanges: hasChanges, isAsking: $confirmingDiscard) { dismiss() }
                }
                // Saves the note and the planned length. A correction below is its own button.
                if model.extraSupport.has(.learning) {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            model.annotate(checkIn, day: entry.day, note: note, planned: planned)
                            dismiss()
                        }
                        .disabled(!hasChanges)
                    }
                }
            }
            .asksBeforeDiscarding(hasChanges, isAsking: $confirmingDiscard) { dismiss() }
        }
        .presentationDetents([.medium, .large])
    }

    /// The picked time on the entry's own day.
    private func onTheDay(_ time: Date) -> Date {
        let day = CheckInText.date(entry.day) ?? Date()
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        return Calendar.current.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: day) ?? day
    }

    private func correct(doneAt: Date?) {
        guard let day = CheckInText.date(entry.day) else { return }
        Task {
            await model.correctCheckIn(checkIn, day: day, doneAt: doneAt)
            dismiss()
        }
    }
}

/// What Inglenook knows, Check-ins: one row per check-in that leads to everything kept about it.
struct CheckInsKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !model.vault.checkIns.isEmpty {
            Section {
                ForEach(model.vault.checkIns) { checkIn in
                    NavigationLink {
                        CheckInKnownView(checkInID: checkIn.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.checkInTitle(checkIn))
                            Text(summary(checkIn)).font(.footnote).foregroundStyle(Brand.inkMuted)
                        }
                    }
                }
            } header: {
                SectionHeader("Check-ins")
            } footer: {
                FooterText("Each day a check-in was due: what was answered and when, and any note or planned length. Tap one to see, change or delete them.")
            }
            .lookRows()
        }
    }

    private func summary(_ checkIn: CheckIn) -> String {
        let entries = model.vault.checkInLog.entries.filter { $0.checkInID == checkIn.id }
        var parts = [entries.count == 1 ? "1 day recorded" : "\(entries.count) days recorded"]
        let notes = entries.filter { $0.note != nil }.count
        if notes > 0 { parts.append(notes == 1 ? "1 note" : "\(notes) notes") }
        if model.checkInTrial(checkIn.id) != nil { parts.append("on a 7 day trial") }
        return parts.joined(separator: ", ")
    }
}

/// Everything kept about one check-in (rule 6): the patterns counted from it, any trial with who
/// suggested it, and every day with where it came from, each to change or delete.
struct CheckInKnownView: View {
    @Environment(AppModel.self) private var model
    let checkInID: String
    @State private var editing: CheckInEntry?
    @State private var confirmingDelete = false

    var body: some View {
        if let checkIn = model.vault.checkIns.first(where: { $0.id == checkInID }) {
            let log = model.vault.checkInLog
            let days = log.entries.filter { $0.checkInID == checkInID }.sorted { $0.day > $1.day }
            List {
                if model.checkInLearningOn {
                    let lines = CheckInPatterns.lines(checkIn, log: log, calendar: .current)
                    if !lines.isEmpty {
                        Section {
                            ForEach(lines, id: \.self) { Text($0) }
                        } header: {
                            SectionHeader("Patterns")
                        } footer: {
                            FooterText("Counted from the days below each time they are shown, and never stored. Deleting days changes them. Learning from check-ins set to Off stops the counting.")
                        }
                        .lookRows()
                    }
                }
                // Shown whenever one is running, so a trial can always be undone, even with learning switched off.
                CheckInTrialSection(checkInID: checkInID)

                Section {
                    if days.isEmpty { Text("Nothing recorded yet").foregroundStyle(Brand.inkMuted) }
                    ForEach(days, id: \.day) { entry in
                        Button {
                            editing = entry
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(CheckInText.day(entry.day)).foregroundStyle(Color.primary)
                                Text(CheckInText.entry(entry)).font(.footnote).foregroundStyle(Brand.inkMuted)
                                if let planned = entry.planned {
                                    Text("Planned \(planned) minutes").font(.footnote).foregroundStyle(Brand.inkMuted)
                                }
                                if let note = entry.note {
                                    Text("Note: \(note)").font(.footnote).foregroundStyle(Brand.inkMuted)
                                }
                                Text(CheckInText.provenance(entry)).font(.footnote).foregroundStyle(Brand.inkMuted)
                            }
                        }
                        .accessibilityHint("Change or delete this day")
                    }
                    .onDelete { offsets in
                        for index in offsets { model.clearDay(checkIn, day: days[index].day) }
                    }
                } header: {
                    SectionHeader("Days")
                } footer: {
                    FooterText("Tap a day to add a note, correct it or delete it. A deleted day stays as Not marked, since every due day has one line. Today's answer is taken back with Undo on Home.")
                }
                .lookRows()

                if days.contains(where: { $0.day < CheckInPlanner.stamp(Date(), .current) }) {
                    Section {
                        Button("Delete all history", role: .destructive) { confirmingDelete = true }
                    } footer: {
                        FooterText("Deletes every past day of this check-in, with its notes. Its history starts again today.")
                    }
                    .lookRows()
                }
            }
            .pushedTitle(model.checkInTitle(checkIn))
            .sheet(item: Binding(get: { editing.map(DayToEdit.init) }, set: { editing = $0?.entry })) { item in
                CheckInDayEditor(checkIn: checkIn, entry: item.entry).talksInFront()
            }
            .confirmationDialog("Delete all history for this check-in?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete all history", role: .destructive) { Task { await model.clearHistory(checkIn) } }
            }
            .lookPage()
        }
    }

    private struct DayToEdit: Identifiable {
        let entry: CheckInEntry
        var id: String { entry.day }
    }
}

extension CheckInText {
    /// Where a day's entry came from, for What Inglenook knows.
    static func provenance(_ entry: CheckInEntry) -> String {
        if entry.addedLater { return "Added later by you." }
        if entry.outcome == .notMarked { return "Written by Inglenook when the day ended with no answer." }
        return "Recorded when it was answered."
    }

    /// "From 14 Dec to 20 Dec." or "The 7 days ended on 20 Dec."
    static func trialDays(_ trial: CheckInTrial) -> String {
        let calendar = Calendar.current
        let first = trial.firstDay(calendar).formatted(.dateTime.day().month(.abbreviated))
        let last = (calendar.date(byAdding: .day, value: -1, to: trial.ends(calendar)) ?? trial.ends(calendar))
            .formatted(.dateTime.day().month(.abbreviated))
        return trial.isOver(now: Date(), calendar: calendar) ? "From \(first) to \(last), now ended." : "From \(first) to \(last)."
    }
}
