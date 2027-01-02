import InglenookCore
import SwiftUI

/// Duplicate events, unused calendars, old completed reminders and empty lists, found on the device.
/// The person picks what goes; nothing is chosen for them. What the scan found is held here only while
/// the screen is open (rule 6).
struct TidyView: View {
    @Environment(AppModel.self) private var model
    @State private var library: TidyLibrary?
    @State private var findings: TidyFindings?
    @State private var before: TidyCounts?
    @State private var chosen: Set<String> = []
    @State private var asking: Batch?
    @State private var working = false
    @State private var result: String?

    /// One kind of delete, saved with one commit.
    enum Batch: String, Identifiable, CaseIterable {
        case events = "calendar.deleteMany"
        case calendars = "calendar.deleteCalendars"
        case reminders = "reminders.deleteMany"
        case lists = "reminders.deleteLists"
        var id: String { rawValue }
        var nouns: (String, String) {
            switch self {
            case .events: ("event", "events")
            case .calendars: ("calendar", "calendars")
            case .reminders: ("reminder", "reminders")
            case .lists: ("list", "lists")
            }
        }
    }

    var body: some View {
        Form {
            if !model.sources.calendarAllowed && !model.sources.remindersAllowed {
                EmptyState(title: "Nothing to look through", systemImage: "calendar",
                           message: "Turn on Calendars or Reminders in Settings, Connections, and allow full access when iOS asks.", showsWay: false)
                SourceSettingsLink(id: .calendar) { Text("Open Calendars") }
                SourceSettingsLink(id: .reminders) { Text("Open Reminders") }
            } else if let findings, let library {
                found(findings, library: library)
            } else {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Looking through your calendars and reminders")
                }
            }
        }
        .navigationTitle(AskShortcut.tidy.menuTitle)
        #if os(iOS)
        // Too long for a large title, which is cut and never wraps.
        .navigationBarTitleDisplayMode(.inline)
        #endif
        // Delete, always in reach at the bottom, as Move is on Clean up. It still asks first.
        .safeAreaInset(edge: .bottom) {
            if let findings, !findings.isEmpty || result != nil { deleteBar }
        }
        .task { await scan() }
        .confirmationDialog(asking.map(question) ?? "", isPresented: Binding(
            get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible, presenting: asking) { batch in
            Button(label(batch), role: .destructive) { Task { await run(batch) } }
        } message: { batch in
            Text(warning(batch))
        }
        .lookPage()
    }

    @ViewBuilder
    private func found(_ findings: TidyFindings, library: TidyLibrary) -> some View {
        Section {
            counts(findings.counts)
        } header: {
            SectionHeader(before == nil ? "On this device" : "Now")
        } footer: {
            if let before { FooterText("Before: " + summary(before)) }
        }
        .lookRows()

        if findings.isEmpty {
            EmptyState(title: "Nothing to tidy", systemImage: "checkmark.circle",
                       message: "No duplicate events, unused calendars, reminders ticked off over a year ago or empty lists.")
        }

        if !findings.duplicates.isEmpty {
            Section {
                ForEach(findings.duplicates) { set in
                    pick(set.kept.title.isEmpty ? "Untitled" : set.kept.title,
                         when(set.kept) + ". Keeps the one in " + calendarTitle(set.kept.calendarID, library),
                         ids: set.extras.map(\.id))
                }
            } header: {
                SelectionHeader(title: "Duplicate events: \(findings.duplicateExtras.count)",
                                ids: findings.duplicateExtras.map(\.id), chosen: $chosen)
            } footer: {
                FooterText("The same title at the same times. Repeating events are left alone.")
            }
            .lookRows()
        }

        if !findings.staleCalendars.isEmpty {
            Section {
                ForEach(findings.staleCalendars) { calendar in
                    pick(calendar.title,
                         calendar.isSubscribed ? "Subscribed, \(calendar.accountTitle)" : calendar.accountTitle,
                         ids: [calendar.id])
                }
            } header: {
                SelectionHeader(title: "Unused calendars: \(findings.staleCalendars.count)",
                                ids: findings.staleCalendars.map(\.id), chosen: $chosen)
            } footer: {
                FooterText("Nothing in them from a year ago to a year ahead. Your default calendar and each account's last calendar stay.")
            }
            .lookRows()
        }

        if !findings.oldReminders.isEmpty {
            Section {
                ForEach(findings.oldReminders) { reminder in
                    pick(reminder.title.isEmpty ? "Untitled" : reminder.title, completedText(reminder, library),
                         ids: [reminder.id])
                }
            } header: {
                SelectionHeader(title: "Ticked off over a year ago: \(findings.oldReminders.count)",
                                ids: findings.oldReminders.map(\.id), chosen: $chosen)
            } footer: {
                FooterText("Repeating reminders and read only lists are left alone. A shared list changes for everyone in it.")
            }
            .lookRows()
        }

        if !findings.emptyLists.isEmpty {
            Section {
                ForEach(findings.emptyLists) { list in
                    pick(list.title, list.accountTitle, ids: [list.id])
                }
            } header: {
                SelectionHeader(title: "Empty lists: \(findings.emptyLists.count)",
                                ids: findings.emptyLists.map(\.id), chosen: $chosen)
            } footer: {
                FooterText("No reminders in them, open or ticked off. Your default list and each account's last list stay. A shared list goes for everyone in it.")
            }
            .lookRows()
        }

        if !canWrite(.calendar) || !canWrite(.reminders) {
            Section {
                NoticeRow("To delete, set Calendars or Reminders to Read and write in Settings, Connections.", kind: .warning)
            }
            .lookRows()
        }
    }

    /// One thing that could go: a row that selects on a tap, with a circle that fills, as rows
    /// are selected in Reminders and Mail.
    private func pick(_ title: String, _ detail: String, ids: [String]) -> some View {
        let on = !ids.isEmpty && Set(ids).isSubset(of: chosen)
        return Button {
            if on { chosen.subtract(ids) } else { chosen.formUnion(ids) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(on ? Color.accentColor : Brand.inkMuted)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Color.primary)
                    Text(detail).font(.footnote).foregroundStyle(Brand.inkMuted)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder
    private func counts(_ counts: TidyCounts) -> some View {
        if model.sources.calendarAllowed {
            ValueRow("Events, from a year ago to a year ahead", value: "\(counts.events)")
            ValueRow("Calendars", value: "\(counts.calendars)")
        }
        if model.sources.remindersAllowed {
            ValueRow("Reminders ticked off", value: "\(counts.completedReminders)")
            ValueRow("Lists", value: "\(counts.lists)")
        }
    }

    /// One Delete for each kind with something selected, since each kind is its own change and
    /// asks its own question. With nothing selected, one that can't be tapped.
    private var deleteBar: some View {
        let batches = Batch.allCases.filter { !picked($0).isEmpty }
        return SelectionActionBar(result: result) {
            if batches.isEmpty {
                Button(role: .destructive) {} label: {
                    Text("Delete").frame(maxWidth: .infinity)
                }
                .disabled(true)
            }
            ForEach(batches) { batch in
                Button(role: .destructive) {
                    asking = batch
                } label: {
                    Text(label(batch)).frame(maxWidth: .infinity)
                }
                .disabled(working || !allowed(batch))
            }
        }
    }

    private func allowed(_ batch: Batch) -> Bool {
        switch batch {
        case .events, .calendars: canWrite(.calendar)
        case .reminders, .lists: canWrite(.reminders)
        }
    }

    private func summary(_ counts: TidyCounts) -> String {
        var parts: [String] = []
        if model.sources.calendarAllowed {
            parts += [TidyRules.count(counts.events, "event", "events"), TidyRules.count(counts.calendars, "calendar", "calendars")]
        }
        if model.sources.remindersAllowed {
            parts += [TidyRules.count(counts.completedReminders, "reminder", "reminders") + " ticked off",
                      TidyRules.count(counts.lists, "list", "lists")]
        }
        return parts.joined(separator: ", ") + "."
    }

    private func label(_ batch: Batch) -> String { label(batch, count: picked(batch).count) }

    private func label(_ batch: Batch, count: Int) -> String {
        "Delete " + TidyRules.count(count, batch.nouns.0, batch.nouns.1)
    }

    private func question(_ batch: Batch) -> String { label(batch) + "?" }

    private func warning(_ batch: Batch) -> String {
        switch batch {
        case .events: "They go from every device signed in to the same account. " + DeletedEvents.question(count: picked(.events).count, canKeep: !model.saysNoCopyKept)
        case .reminders: "They go from every device signed in to the same account. Inglenook can't bring them back."
        case .calendars: "They go from every device signed in to the same account. Inglenook can't bring back a calendar or what is in it."
        case .lists: "They go from every device signed in to the same account."
        }
    }

    /// The ids chosen in this batch's section, as they are now.
    private func picked(_ batch: Batch) -> [String] {
        guard let findings else { return [] }
        let ids: [String] = switch batch {
        case .events: findings.duplicateExtras.map(\.id)
        case .calendars: findings.staleCalendars.map(\.id)
        case .reminders: findings.oldReminders.map(\.id)
        case .lists: findings.emptyLists.map(\.id)
        }
        return ids.filter { chosen.contains($0) }
    }

    private func run(_ batch: Batch) async {
        let ids = picked(batch)
        guard !ids.isEmpty else { return }
        working = true
        if before == nil { before = findings?.counts }
        result = await model.tidy(batch.rawValue, ids: ids)
        chosen.subtract(ids)
        await scan()
        working = false
    }

    private func scan() async {
        var read = await model.sources.tidyLibrary()
        // Copies in different people's calendars are each person's own, and never offered.
        read.personTags = model.vault.personTags
        library = read
        findings = TidyRules.findings(in: read, now: Date())
        let offered = Set((findings?.duplicateExtras.map(\.id) ?? []) + (findings?.staleCalendars.map(\.id) ?? [])
                          + (findings?.oldReminders.map(\.id) ?? []) + (findings?.emptyLists.map(\.id) ?? []))
        chosen.formIntersection(offered)
    }

    private func canWrite(_ id: ConnectorID) -> Bool { model.vault.policy.allows(.write, on: id) }

    private func calendarTitle(_ id: String, _ library: TidyLibrary) -> String {
        library.calendars.first { $0.id == id }?.title ?? "a calendar"
    }

    private func when(_ event: TidyEvent) -> String {
        event.isAllDay
            ? event.start.formatted(date: .abbreviated, time: .omitted) + ", all day"
            : event.start.formatted(Date.FormatStyle(date: .abbreviated).hour().minute())
    }

    private func completedText(_ reminder: TidyReminder, _ library: TidyLibrary) -> String {
        let list = library.lists.first { $0.id == reminder.listID }?.title ?? "a list"
        let date = reminder.completed.map { ", ticked off " + $0.formatted(date: .abbreviated, time: .omitted) } ?? ""
        return list + date
    }
}
