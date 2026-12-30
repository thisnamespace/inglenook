import InglenookCore
import SwiftUI

/// Settings, Only me: the calendars and lists that are private, and each single thing marked, all in
/// one place to change or delete (rule 6). It says plainly what Inglenook can't hide.
struct OnlyMeView: View {
    @Environment(AppModel.self) private var model
    @State private var problem: String?

    var body: some View {
        Form {
            Section {
                Text("For presents and other private things. They stay on your own Home, marked Only me, and out of Everyone in Calendar, the Board as a screen, the widget, the Lock Screen, Siri and a day you share. No AI off this device sees them.")
                    .fixedSize(horizontal: false, vertical: true)
            } footer: {
                FooterText("Don't use it for anything someone else needs to keep a child safe, such as an allergy or who is picking them up.")
            }
            .lookRows()
            choices(list: false)
            choices(list: true)
            marks
            Section {
                Text("Anyone you share a calendar or list with in Apple's apps can see what is in it, whatever you choose here. To check one, open Apple's Calendar or Reminders and look at its sharing.")
                    .fixedSize(horizontal: false, vertical: true)
                Text("Apple's own alerts and widgets still show it on this phone. To leave it out of Apple's Calendar widget, choose the calendars that widget shows.")
                    .fixedSize(horizontal: false, vertical: true)
                Text("A shared Apple Account, a joint bank account or a shop's emails can give a present away too.")
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                SectionHeader("What this can't hide")
            }
            .lookRows()
        }
        .navigationTitle("Only me")
        .lookPage()
    }

    @ViewBuilder private func choices(list: Bool) -> some View {
        let all = model.sources.calendarsForOnlyMe(list: list)
        Section {
            ForEach(all) { item in
                Toggle(isOn: Binding(get: { model.vault.onlyMe.calendars.contains(item.id) },
                                     set: { on in Task { await model.setOnlyMe(item.id, on: on) } })) {
                    VStack(alignment: .leading) {
                        Text(item.title)
                        Text(item.account).font(.footnote).foregroundStyle(Brand.inkMuted)
                    }
                }
            }
            if !all.contains(where: { $0.title == "Private" }), list ? model.canWriteReminders : model.canWriteCalendar {
                Button(list ? "Make a list called Private" : "Make a calendar called Private") {
                    Task {
                        problem = nil
                        do { try await model.makePrivate(list: list) } catch { problem = error.localizedDescription }
                    }
                }
            }
            if all.isEmpty { Text(list ? "No reminder lists to show." : "No calendars to show.").foregroundStyle(Brand.inkMuted) }
            if let problem { NoticeRow(problem, kind: .problem) }
        } header: {
            SectionHeader(list ? "Reminder lists" : "Calendars")
        } footer: {
            FooterText(list ? "Everything in a list you turn on is Only me."
                       : "Everything in a calendar you turn on is Only me. Inglenook can't tell whether a calendar is shared, so check in Apple's Calendar first.")
        }
        .lookRows()
    }

    @ViewBuilder private var marks: some View {
        let marks = model.vault.onlyMe.marks
        if !marks.isEmpty {
            Section {
                ForEach(marks) { mark in ValueRow(words(mark), value: mark.kind.label) }
                    .onDelete { offsets in
                        let gone = offsets.map { marks[$0] }
                        model.update { vault in gone.forEach { vault.onlyMe.clear($0.kind, $0.itemID) } }
                    }
            } header: {
                SectionHeader("Marked one at a time")
            } footer: {
                FooterText("Deleting a line takes the mark away, not the thing itself.")
            }
            .lookRows()
        }
    }

    private func words(_ mark: OnlyMeMark) -> String {
        switch mark.kind {
        case .outing: model.vault.outings.outings.first { $0.id.uuidString == mark.itemID }?.place.name ?? "Something deleted"
        case .fact: model.vault.memory.first { $0.id.uuidString == mark.itemID }?.text ?? "Something deleted"
        case .conversation, .listItem: mark.kind.label
        }
    }
}

/// "Only me" on the event form: moves the event to the private calendar, or makes one first.
struct OnlyMeEventRow: View {
    @Environment(AppModel.self) private var model
    @Binding var calendarID: String
    /// The calendar it was in when the form opened, for an event already in the calendar.
    let openedIn: DeviceSources.CalendarInfo?
    @State private var before: String?
    @State private var problem: String?

    private var isOn: Bool { model.vault.onlyMe.calendars.contains(calendarID) }

    var body: some View {
        Section {
            Toggle("Only me", isOn: Binding(get: { isOn }, set: { on in Task { await set(on) } }))
            if let problem { NoticeRow(problem, kind: .problem) }
        } footer: {
            if isOn, let openedIn, !model.vault.onlyMe.calendars.contains(openedIn.id) {
                FooterText("Saving moves it out of \(openedIn.title). Anyone you share \(openedIn.title) with may have seen it already.")
            } else if isOn {
                FooterText("Out of Everyone in Calendar, the Board as a screen, the widget, the Lock Screen and Siri, and no AI off this device sees it. Once it's saved, open it to show the family Doctor or Busy instead. Don't use it for something that keeps a child safe, such as a pick-up.")
            } else if model.privateCalendarID == nil {
                FooterText("Makes a calendar called Private in your own account and puts this in it.")
            }
        }
        .lookRows()
    }

    private func set(_ on: Bool) async {
        problem = nil
        guard on else {
            calendarID = before ?? openedIn.flatMap { model.vault.onlyMe.calendars.contains($0.id) ? nil : $0.id }
                ?? model.sources.calendarsForOnlyMe(list: false).first { !model.vault.onlyMe.calendars.contains($0.id) }?.id ?? calendarID
            return
        }
        before = calendarID
        do {
            if model.privateCalendarID == nil { try await model.makePrivate(list: false) }
            if let id = model.privateCalendarID { calendarID = id }
        } catch {
            problem = error.localizedDescription
        }
    }
}
