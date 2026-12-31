import InglenookCore
import SwiftUI

// Check-ins on screen: "Still to do today" on Today, answering one, adding and editing them in
// Settings, and each one's History. Plain code, no brain.

/// Home's card for today's check-ins. Absent when nothing is due today.
struct CheckInSection: View {
    @Environment(AppModel.self) private var model
    /// The check-in whose sheet is open. Held by Home: a sheet on a section inside a list doesn't present.
    @Binding var open: CheckIn?
    /// These and no others, for a home with check-ins off it: the ones asking now. Nil is all of today's.
    var only: [CheckIn]?
    @State private var notificationsOff = false
    /// The rest are on the page.
    private static let most = 3

    var body: some View {
        let all = only ?? model.checkInsToday
        // The ones asking now, and a medicine nobody marked, are always among them.
        let first = Set((model.checkInsAskingNow + model.missedMedicines(now: HomeClock.now)).map(\.id))
        let due = (all.filter { first.contains($0.id) } + all.filter { !first.contains($0.id) }).prefix(max(Self.most, first.count))
        if !due.isEmpty {
            Section {
                if notificationsOff { NoticeRow(CheckInText.notificationsOff, kind: .warning) }
                ForEach(due) { checkIn in
                    CheckInRow(checkIn: checkIn) { open = checkIn }
                }
                if all.count > due.count { NavigationLink("All \(all.count) check-ins") { CheckInsSettingsView() } }
            } header: {
                SectionHeader("Still to do today")
            } footer: {
                if only == nil, let line = model.checkInsTodayLine { FooterText(line) }
            }
            .task { notificationsOff = await !model.checkInNotificationsAllowed() }
            .lookRows()
        }
    }
}

struct CheckInRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let checkIn: CheckIn
    let onOpen: () -> Void
    /// Goes up each time Done here was recorded, for the haptic.
    @State private var marked = 0

    var body: some View {
        let state = model.checkInState(checkIn)
        // At the largest text sizes Done goes under the words, the full width, so neither is
        // squeezed into breaking letter by letter.
        let large = typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    Image(systemName: CheckInText.symbol(state))
                        .font(.title3)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.checkInTitle(checkIn)).foregroundStyle(Color.primary)
                        if let step = model.checkInStepLine(checkIn) {
                            Text("Now: \(step)").font(.footnote.weight(.semibold)).foregroundStyle(Color.primary)
                        }
                        Text(CheckInText.status(state, checkIn: checkIn)).font(.footnote).foregroundStyle(Brand.inkMuted)
                    }
                    // Beside Done the words have little room: they wrap and grow down, never cut
                    // ("Asks from 08:00 to 11:00", audit on iPhone, 28 Dec 2026).
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Shows the answers and history")

            // After the last ask too: a late Done replaces Not marked.
            if state.takesDone {
                Button {
                    Task {
                        if await model.completeStep(checkIn) == nil { marked += 1 }
                    }
                } label: {
                    Text("Done").frame(maxWidth: large ? .infinity : nil)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Done: \(model.checkInStepLine(checkIn) ?? model.checkInTitle(checkIn))")
            }
        }
        .sensoryFeedback(.success, trigger: marked)
    }
}

/// Answering a check-in, or seeing when it was done with Undo. Tapping a done row doesn't untick it.
struct CheckInSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let checkIn: CheckIn
    @State private var problem: String?
    /// Goes up each time Done here was recorded, for the haptic.
    @State private var marked = 0

    var body: some View {
        NavigationStack {
            Form {
                let state = model.checkInState(checkIn)
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.checkInTitle(checkIn)).font(.headline)
                        Text(CheckInText.status(state, checkIn: checkIn)).foregroundStyle(Brand.inkMuted)
                    }
                    .accessibilityElement(children: .combine)
                }
                .lookRows()
                switch state {
                case .waiting:
                    if let current = model.vault.checkInLog.currentStep(of: checkIn, now: Date(), calendar: .current) {
                        Section {
                            ForEach(Array(checkIn.routineSteps.enumerated()), id: \.offset) { index, step in
                                Label(step, systemImage: index < current ? "checkmark.circle.fill"
                                                         : index == current ? "circle.inset.filled" : "circle")
                                    .accessibilityLabel(step + (index < current ? ", done" : index == current ? ", now" : ""))
                            }
                        } header: {
                            SectionHeader("Steps")
                        }
                        .lookRows()
                    }
                    // Done is the one prominent button. The ways to put it off sit quietly under it.
                    Section {
                        Button {
                            Task {
                                if let problem = await model.completeStep(checkIn) {
                                    self.problem = problem
                                } else {
                                    marked += 1
                                    if case .done = model.checkInState(checkIn) { dismiss() }
                                }
                            }
                        } label: {
                            Text(model.checkInStepLine(checkIn).map { "Done: \($0)" } ?? "Done")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .foregroundStyle(Brand.onTile)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }
                    .lookRows()
                    Section {
                        Menu("Ask me later") {
                            Button("In 10 minutes") { answer(.later(until: Date().addingTimeInterval(10 * 60))) }
                            Button("In 30 minutes") { answer(.later(until: Date().addingTimeInterval(30 * 60))) }
                            Button("In 1 hour") { answer(.later(until: Date().addingTimeInterval(60 * 60))) }
                            if let after = model.afterNextEvent() {
                                Button("After my next event, at \(after.formatted(.dateTime.hour().minute()))") {
                                    answer(.later(until: after))
                                }
                            }
                        }
                        Button("Skip today") { answer(.skip(at: Date())) }
                    }
                    .lookRows()
                case .done, .skipped:
                    Section {
                        Button("Undo") {
                            Task {
                                await model.undoCheckIn(checkIn)
                                dismiss()
                            }
                        }
                    } footer: {
                        TipText("Goes back to waiting, and Inglenook asks again.")
                    }
                    .lookRows()
                case .notMarked:
                    // Done after the last ask still counts, in place of Not marked.
                    Section {
                        Button("Done") {
                            Task {
                                if let problem = await model.completeStep(checkIn) {
                                    self.problem = problem
                                } else {
                                    marked += 1
                                    dismiss()
                                }
                            }
                        }
                    } footer: {
                        TipText("Records it as done now, in place of Not marked.")
                    }
                    .lookRows()
                case .notDue:
                    EmptyView()
                }
                Section {
                    NavigationLink("History") { CheckInHistoryView(checkIn: checkIn) }
                } footer: {
                    if model.finishedTrials.contains(where: { $0.checkInID == checkIn.id }) {
                        FooterText("A 7 day trial has ended. History shows the counts before and after, to keep the change or go back.")
                    }
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle("Check-in")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(.close)
            .sensoryFeedback(.success, trigger: marked)
            .alert("Not recorded", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK") { problem = nil }
            } message: {
                Text(problem ?? "")
            }
        }
    }

    private func answer(_ answer: CheckInAnswer) {
        Task {
            if let problem = await model.answer(answer, for: checkIn) {
                self.problem = problem
            } else {
                dismiss()
            }
        }
    }
}

/// To do, Check-ins: the list, with add, edit and delete.
struct CheckInsSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: CheckIn?
    @State private var notificationsOff = false
    /// Why an alarm that is switched on wouldn't ring.
    @State private var alarmNotice: String?

    var body: some View {
        let plannedUntil = model.checkInsPlannedUntil
        List {
            if notificationsOff, !model.checkIns.isEmpty {
                Section { NoticeRow(CheckInText.notificationsOff, kind: .warning) }
                .lookRows()
            }
            if let alarmNotice {
                Section { NoticeRow(alarmNotice, kind: .warning) }
                .lookRows()
            }
            if model.checkIns.isEmpty {
                EmptyState(title: "No check-ins", systemImage: "checkmark.circle",
                           message: "A check-in asks whether something has been done, on the days you choose.")
            }
            Section {
                // As saved, so editing one never drops what a switched-off feature hides.
                ForEach(model.vault.checkIns) { checkIn in
                    Button {
                        editing = checkIn
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.checkInTitle(checkIn)).foregroundStyle(Color.primary)
                            Text(CheckInText.schedule(model.extraSupport.applied(to: checkIn))).font(.footnote).foregroundStyle(Brand.inkMuted)
                            Text(model.vault.deviceThatAsks(checkIn).map { "Asks on \($0)" } ?? CheckInText.plannedUntil(plannedUntil[checkIn.id]))
                                .font(.footnote).foregroundStyle(Brand.inkMuted)
                        }
                    }
                }
                .onDelete { offsets in
                    let gone = offsets.map { model.vault.checkIns[$0] }
                    Task { for checkIn in gone { await model.deleteCheckIn(checkIn) } }
                }
            } footer: {
                FooterText("Kept in the vault on this device. Deleting a check-in deletes its history. Inglenook plans the asks for the next \(CheckInScheduler.daysAhead) days each time you open it, so open it before the last one.")
            }
            .lookRows()
            Section {
                Picker("Keep history for", selection: Binding(
                    get: { model.vault.checkInHistory },
                    set: { length in Task { await model.setCheckInHistory(length) } })) {
                    ForEach(CheckInHistoryLength.allCases) { Text($0.label).tag($0) }
                }
            } footer: {
                FooterText("Older days are deleted. Choosing a shorter time deletes them straight away.")
            }
            .lookRows()
        }
        .navigationTitle("Check-ins")
        .task { notificationsOff = await !model.checkInNotificationsAllowed() }
        // Again when a check-in is added, changed or deleted.
        .task(id: model.vault.checkIns) { alarmNotice = await model.checkInAlarmNotice() }
        .toolbar {
            Button {
                editing = CheckIn(subject: .own(question: ""), start: 8 * 60, lastAsk: 11 * 60, created: Date())
            } label: {
                Label("Add a check-in", systemImage: "plus")
            }
        }
        .sheet(item: $editing) { checkIn in CheckInEditor(checkIn: checkIn).talksInFront() }
        .lookPage()
    }
}

struct CheckInEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var question: String
    @State private var person: String
    @State private var weekdays: Set<Int>
    @State private var start: Date
    @State private var last: Date
    @State private var keepAsking: Bool
    @State private var gap: Int
    @State private var maxTries: Int
    @State private var isMedication: Bool
    @State private var routine: [String]
    @State private var afterLastEvent: Bool
    /// How far the asks climb: 0 is the sound each time, 1 speaks from the second ask, 2 also
    /// says it twice from the third.
    @State private var voiceSteps: Int
    @State private var shrinkingGap: Bool
    /// "Finish with an alarm". Kept as saved where it can't be shown: on a Mac, or with stronger asks off.
    @State private var alarm: Bool
    /// Why it wouldn't ring, under its switch.
    @State private var alarmProblem: String?
    /// Minutes planned, 0 for none.
    @State private var planned: Int
    /// Which of the person's devices asks, by its id. Empty until one has taken it.
    @State private var asksOn: String
    @State private var chime: CheckInChime?
    private let original: CheckIn
    private let isNew: Bool

    init(checkIn: CheckIn) {
        original = checkIn
        if case .own(let text) = checkIn.subject {
            _question = State(initialValue: text)
            isNew = text.isEmpty
        } else {
            _question = State(initialValue: "")
            isNew = false
        }
        _person = State(initialValue: checkIn.person ?? "")
        _weekdays = State(initialValue: checkIn.weekdays)
        _start = State(initialValue: Self.date(checkIn.start))
        _last = State(initialValue: Self.date(checkIn.lastAsk))
        _keepAsking = State(initialValue: checkIn.keepAsking)
        _gap = State(initialValue: checkIn.gap)
        _voiceSteps = State(initialValue: checkIn.steps.contains(.voiceTwice) ? 2 : checkIn.steps.contains(.voice) ? 1 : 0)
        _shrinkingGap = State(initialValue: checkIn.shrinkingGap)
        _alarm = State(initialValue: checkIn.finishesWithAlarm)
        _maxTries = State(initialValue: checkIn.maxTries)
        _isMedication = State(initialValue: checkIn.isMedication)
        _routine = State(initialValue: checkIn.routineSteps)
        _afterLastEvent = State(initialValue: checkIn.startsAfterLastEvent)
        _planned = State(initialValue: checkIn.planned ?? 0)
        _asksOn = State(initialValue: checkIn.asksOn ?? "")
        _chime = State(initialValue: checkIn.chime)
    }

    /// The boxes put back after a lock, from the check-in as it stood.
    private func putBack(_ checkIn: CheckIn) {
        if case .own(let text) = checkIn.subject { question = text }
        person = checkIn.person ?? ""
        weekdays = checkIn.weekdays
        start = Self.date(checkIn.start)
        last = Self.date(checkIn.lastAsk)
        keepAsking = checkIn.keepAsking
        gap = checkIn.gap
        voiceSteps = checkIn.steps.contains(.voiceTwice) ? 2 : checkIn.steps.contains(.voice) ? 1 : 0
        shrinkingGap = checkIn.shrinkingGap
        alarm = checkIn.finishesWithAlarm
        maxTries = checkIn.maxTries
        isMedication = checkIn.isMedication
        routine = checkIn.routineSteps
        afterLastEvent = checkIn.startsAfterLastEvent
        planned = checkIn.planned ?? 0
        asksOn = checkIn.asksOn ?? ""
        chime = checkIn.chime
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if case .reminder = original.subject {
                        Text(model.checkInTitle(original))
                    } else {
                        TextField("Question, such as Have you taken your morning medication?", text: $question, axis: .vertical)
                    }
                    if !model.vault.everyone.isEmpty {
                        Picker("Whose", selection: $person) {
                            Text("No one in particular").tag("")
                            ForEach(model.vault.everyone, id: \.self) { Text($0).tag($0) }
                        }
                    }
                }
                .lookRows()

                Section {
                    if typeSize.isAccessibilitySize {
                        // No room for seven side by side: one switch a row, with the day in full.
                        ForEach(Self.weekdayOrder, id: \.self) { weekday in
                            Toggle(Calendar.current.weekdaySymbols[weekday - 1], isOn: dayBinding(weekday))
                        }
                    } else {
                        // One row of seven, as Clock's alarm repeats are chosen. VoiceOver hears the day in full.
                        HStack(spacing: 4) {
                            ForEach(Self.weekdayOrder, id: \.self) { weekday in
                                Toggle(isOn: dayBinding(weekday)) {
                                    Text(Calendar.current.veryShortWeekdaySymbols[weekday - 1])
                                        .frame(maxWidth: .infinity, minHeight: 30)
                                }
                                .toggleStyle(.button)
                                .buttonStyle(.bordered)
                                .accessibilityLabel(Calendar.current.weekdaySymbols[weekday - 1])
                            }
                        }
                    }
                } header: {
                    SectionHeader("Days")
                }
                .lookRows()

                Section {
                    DatePicker("First ask", selection: $start, displayedComponents: .hourAndMinute)
                    DatePicker("Last ask", selection: $last, in: start..., displayedComponents: .hourAndMinute)
                    Toggle(isOn: $afterLastEvent) { Text("Start after the day's last event").fixedSize(horizontal: false, vertical: true) }
                    // Part of Extra support: absent while that feature is off, and what was saved is kept.
                    if model.extraSupport.has(.keepAsking) {
                        Toggle(isOn: $keepAsking) { Text("Keep asking until answered").fixedSize(horizontal: false, vertical: true) }
                    }
                    if keepAsking, model.extraSupport.has(.keepAsking) {
                        Stepper("Every \(gap) minutes", value: $gap, in: CheckInPlanner.shortestGap...120, step: 5)
                        Stepper("At most \(maxTries) times a day", value: $maxTries, in: 1...20)
                    }
                } footer: {
                    FooterText(afterLastEvent
                        ? "After the last ask, an unanswered check-in is Not marked. Tomorrow starts clean. It first asks when the last event in your calendar ends that day, or at the first ask time on a day with none. Inglenook plans this each time you open it, so open it after the calendar changes."
                        : "After the last ask, an unanswered check-in is Not marked. Tomorrow starts clean.")
                }
                .lookRows()

                ChimeSection(chime: $chime)

                // Stronger asks, part of Extra support: absent while off, and what was saved is kept.
                if keepAsking, model.extraSupport.has(.keepAsking), model.extraSupport.has(.ladder) {
                    Section {
                        // Two switches, not a picker: a picker's value is cut short at large text sizes.
                        Toggle("Say it aloud from the second ask", isOn: Binding(
                            get: { voiceSteps >= 1 },
                            set: { voiceSteps = $0 ? max(voiceSteps, 1) : 0 }))
                        if voiceSteps >= 1 {
                            Toggle("Say it twice from the third ask", isOn: Binding(
                                get: { voiceSteps >= 2 },
                                set: { voiceSteps = $0 ? 2 : 1 }))
                        }
                        Toggle("Ask more often from the third ask", isOn: $shrinkingGap)
                        HowThisWorksLink("How saying it aloud works", paragraphs: [
                            "Said aloud, the ask is a short clip in the voice chosen in Settings, made on this device.",
                            "The clip sits outside the vault so iOS can play it while Inglenook is locked.",
                            "At Counts only it says a first name and \"check-in\". At Titles, times and names it says the question.",
                            "With the briefing off there is no clip, only the sound. It is deleted with the check-in."
                        ])
                    } footer: {
                        FooterText("Said aloud, the ask is a short clip made on this device, and says no more than your briefing level allows.")
                    }
                    .lookRows()
                    #if os(iOS)
                    alarmSection
                    #endif
                }

                if case .own = original.subject, model.extraSupport.has(.routines) {
                    Section {
                        ForEach(routine.indices, id: \.self) { index in
                            TextField("Step \(index + 1)", text: $routine[index])
                        }
                        .onDelete { routine.remove(atOffsets: $0) }
                        Button("Add a step") { routine.append("") }
                    } header: {
                        SectionHeader("Steps")
                    } footer: {
                        TipText("Optional. A routine, such as Medication, Breakfast, Teeth, shows one step at a time and is done when the last one is.")
                    }
                    .lookRows()
                }

                // Learning what works, part of Extra support: absent while off, and what was saved is kept.
                if model.extraSupport.has(.learning) {
                    Section {
                        Stepper(planned == 0 ? "No planned length" : "Planned: \(planned) minutes", value: $planned,
                                in: 0...CheckInEntry.longestPlanned, step: 5)
                    } footer: {
                        TipText("Optional. Each day records the length planned, and you can change it on that day in History.")
                    }
                    .lookRows()
                }

                if let own = model.vault.ownDevices, own.isInStep, !own.otherDevices.isEmpty {
                    Section {
                        Picker("Ask on", selection: $asksOn) {
                            // One not taken yet, or whose device has gone, asks here.
                            if asksOn != CheckIn.everyDevice, !own.approvedDevices.contains(where: { $0.id.uuidString == asksOn }) {
                                Text("This device").tag(asksOn)
                            }
                            ForEach(own.approvedDevices) { device in
                                Text(device.id == own.deviceID ? "This device" : device.name).tag(device.id.uuidString)
                            }
                            Text("All my devices").tag(CheckIn.everyDevice)
                        }
                    } footer: {
                        FooterText("It shows on all of them, and an answer on one reaches the others when they're next in step. Until then, another can still ask. The device you choose has to be opened now and then to keep the asks coming.")
                    }
                    .lookRows()
                }

                Section {
                    Toggle("This is medication", isOn: $isMedication)
                } footer: {
                    FooterText("A medication check-in can't be marked done twice in a day. Inglenook records it and never advises on a dose.")
                }
                .lookRows()

                Section {
                    EmptyView()
                } footer: {
                    FooterText(lockScreenNote)
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle(isNew ? "New check-in" : "Check-in")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(keeping: Binding(get: { edited }, set: { putBack($0) }), as: .checkIn, of: original.id) { checkIn in
                if case .own(let text) = checkIn.subject { text } else { "" }
            }
            .saveButton(missing: missing) { save() }
        }
    }

    #if os(iOS)
    /// The last of the stronger asks, for one that must not be missed. iOS is asked for its
    /// permission as this is switched on, and at no other time.
    private var alarmSection: some View {
        Section {
            Toggle(isOn: Binding(get: { alarm }, set: { switchAlarm($0) })) {
                Text("Finish with an alarm").fixedSize(horizontal: false, vertical: true)
            }
            if alarm, Self.minutes(last) <= Self.minutes(start) { NoticeRow(CheckInText.alarmNeedsRoom, kind: .warning) }
            if let alarmProblem { NoticeRow(alarmProblem, kind: .warning) }
        } footer: {
            FooterText("If you answer none of the asks, an alarm rings on this device, through silent mode and a Focus, no later than the last ask. Stopping it doesn't mark the check-in done. If you lock or hide Inglenook with iOS's own setting, the alarm can fail to ring and nothing will tell you.")
        }
        .lookRows()
        .onAppear { if alarm { alarmProblem = model.checkInAlarmProblem } }
    }

    private func switchAlarm(_ on: Bool) {
        alarm = on
        alarmProblem = nil
        guard on else { return }
        Task {
            if !model.isUITest, !(await CheckInAlarmScheduler.askPermission()) {
                // Refused: the switch goes back, and says where to change it.
                alarm = false
                alarmProblem = CheckInText.alarmsRefused
            } else if alarm {
                alarmProblem = model.checkInAlarmProblem
            }
        }
    }
    #endif

    private func dayBinding(_ weekday: Int) -> Binding<Bool> {
        Binding(get: { weekdays.contains(weekday) },
                set: { on in if on { weekdays.insert(weekday) } else { weekdays.remove(weekday) } })
    }

    private var missing: String? {
        if case .reminder = original.subject { return WhatIsMissing.checkIn(question: nil, days: weekdays.count) }
        return WhatIsMissing.checkIn(question: question, days: weekdays.count)
    }

    /// The steps chosen.
    private var steps: [CheckInStep] {
        var steps: [CheckInStep] = [.banner]
        if voiceSteps >= 1 { steps.append(.voice) }
        if voiceSteps >= 2 { steps.append(.voiceTwice) }
        if alarm { steps.append(.alarm) }
        return steps
    }

    private var lockScreenNote: String {
        switch model.vault.lockScreenSettings.level {
        case .details: "On the lock screen it shows the question and whose it is, as your briefing level allows."
        case .summary, .off: "On the lock screen it says only that a check-in is waiting, as your briefing level allows."
        }
    }

    /// The check-in as the form stands.
    private var edited: CheckIn {
        var checkIn = original
        if case .own = original.subject {
            checkIn.subject = .own(question: question.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        var form = CheckIn(id: checkIn.id, subject: checkIn.subject, person: person.isEmpty ? nil : person,
                           weekdays: weekdays, start: Self.minutes(start), lastAsk: Self.minutes(last), gap: gap,
                           maxTries: maxTries, keepAsking: keepAsking, steps: steps,
                           shrinkingGap: shrinkingGap, isMedication: isMedication, created: checkIn.created,
                           routine: routine, afterLastEvent: afterLastEvent, planned: planned)
        form.asksOn = asksOn.isEmpty ? nil : asksOn
        form.chime = chime
        return form
    }

    private func save() {
        let saved = edited
        Task {
            await model.saveCheckIn(saved)
            dismiss()
        }
    }

    /// Monday first, as in the UK.
    static let weekdayOrder = [2, 3, 4, 5, 6, 7, 1]

    static func date(_ minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
    }

    static func minutes(_ date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}

/// One check-in's record: a month in symbols, the last 14 due days, one line of fact, and export.
/// With Learning what works on, also what was noticed, any trial, and a note and planned length on each day.
struct CheckInHistoryView: View {
    @Environment(AppModel.self) private var model
    let checkIn: CheckIn
    @State private var correcting: CheckInEntry?

    var body: some View {
        let recent = CheckInPatterns.recent(checkIn, log: model.vault.checkInLog)
        List {
            Section {
                CheckInMonthGrid(checkIn: checkIn)
                if let fact = CheckInPatterns.fact(checkIn, log: model.vault.checkInLog, calendar: .current) {
                    Text(fact)
                }
            } footer: {
                FooterText("Filled: done. Dash: skipped. Dotted: not marked. Empty: not due.")
            }
            .lookRows()

            // A running trial shows whatever the switches say, so it can always be undone.
            CheckInTrialSection(checkInID: checkIn.id)
            if model.checkInLearningOn { CheckInNoticed(checkInID: checkIn.id) }

            Section {
                if recent.isEmpty { Text("Nothing recorded yet") }
                ForEach(recent, id: \.day) { entry in
                    let today = entry.day == CheckInPlanner.stamp(Date(), .current)
                    Button {
                        correcting = entry
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(CheckInText.day(entry.day)).foregroundStyle(Color.primary)
                            Text(CheckInText.entry(entry)).font(.footnote).foregroundStyle(Brand.inkMuted)
                            if let note = entry.note, model.extraSupport.has(.learning) {
                                Text("Note: \(note)").font(.footnote).foregroundStyle(Brand.inkMuted)
                            }
                        }
                    }
                    // Today can't be corrected, only noted: Undo on Today takes an answer back.
                    .disabled(today && !model.extraSupport.has(.learning))
                    .accessibilityHint(model.extraSupport.has(.learning) ? "Add a note or correct this day" : "Correct this day")
                }
            } header: {
                SectionHeader("Last \(CheckInPatterns.recentDays) due days")
            } footer: {
                FooterText("The share button exports this history as a CSV file. It leaves Inglenook only if you share it.")
            }
            .lookRows()
        }
        .navigationTitle("History")
        // In the toolbar, where iOS puts sharing. As a row at the foot of the list, the iPad audit
        // found its text clipped at the sheet's edge, depending on where the list had scrolled.
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: CheckInExport.csv(checkIn, title: model.checkInTitle(checkIn), log: model.vault.checkInLog,
                                                  calendar: .current),
                          preview: SharePreview("Check-in history")) {
                    Label("Export as CSV", systemImage: "square.and.arrow.up")
                }
            }
        }
        .sheet(item: Binding(get: { correcting.map(DayToCorrect.init) }, set: { correcting = $0?.entry })) { item in
            CheckInDayEditor(checkIn: checkIn, entry: item.entry).talksInFront()
        }
        .lookPage()
    }

    private struct DayToCorrect: Identifiable {
        let entry: CheckInEntry
        var id: String { entry.day }
    }
}

/// This month in symbols, one per day, Monday first.
struct CheckInMonthGrid: View {
    @Environment(AppModel.self) private var model
    let checkIn: CheckIn

    var body: some View {
        let calendar = Calendar.current
        let now = Date()
        let interval = calendar.dateInterval(of: .month, for: now)
        let first = interval?.start ?? now
        let count = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
        // Monday is the first column: blanks before the 1st.
        let lead = (calendar.component(.weekday, from: first) + 5) % 7
        let days = (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: first) }
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

        let states = days.filter { calendar.startOfDay(for: $0) <= calendar.startOfDay(for: now) }
            .map { model.vault.checkInLog.state(of: checkIn, on: $0, now: now, calendar: calendar) }

        VStack(alignment: .leading, spacing: 8) {
            Text(now.formatted(.dateTime.month(.wide).year())).font(.headline)
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(0..<lead, id: \.self) { _ in Color.clear.frame(height: 1) }
                ForEach(days, id: \.self) { day in
                    let state = model.vault.checkInLog.state(of: checkIn, on: day, now: now, calendar: calendar)
                    let future = calendar.startOfDay(for: day) > calendar.startOfDay(for: now)
                    Image(systemName: future ? "circle" : CheckInText.symbol(state))
                        .foregroundStyle(.tint)
                        .opacity(future || state == .notDue ? 0.35 : 1)
                        // Grows with the text size, so rows never overlap.
                        .frame(minHeight: 24)
                }
            }
            // The line below says the same in words, for VoiceOver and at a glance.
            .accessibilityHidden(true)
            Text(CheckInText.monthSummary(states))
        }
        .padding(.vertical, 4)
    }
}

/// The words and symbols for a check-in's state, in one place.
enum CheckInText {
    static let notificationsOff = "Notifications are off for Inglenook, so check-ins can't ask. Turn them on in the Settings app, under Notifications, Inglenook."

    static let alarmNeedsBriefing = "No alarm rings while nothing may show outside the lock. Turn Calendars on in Settings, Connections, and choose a level in Notifications, under your face on Home."
    static let alarmsRefused = "Inglenook may not set alarms. Allow them in the Settings app, under Apps, Inglenook, then switch Finish with an alarm on."
    static let alarmsNotAsked = "This device hasn't been asked to allow alarms. Switch Finish with an alarm off and on again in the check-in, and allow it."
    static let alarmsNotAllSet = "iOS didn't take every alarm, so a check-in may finish without one. Switch Finish with an alarm off for the check-ins that need it least."
    static let alarmNeedsRoom = "Make the last ask later than the first. The alarm only rings after an ask you didn't answer."

    /// "Planned until Wednesday 16 December", or why nothing is.
    static func plannedUntil(_ date: Date?) -> String {
        guard let date else { return "Nothing planned in the next \(CheckInScheduler.daysAhead) days" }
        return "Planned until " + date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    static func symbol(_ state: CheckInState) -> String {
        switch state {
        case .done: "checkmark.circle.fill"
        case .skipped: "minus.circle"
        case .notMarked: "circle.dotted"
        case .waiting: "circle"
        case .notDue: "circle"
        }
    }

    static func status(_ state: CheckInState, checkIn: CheckIn) -> String {
        switch state {
        case .done(let at): at.map { "Done at \(time($0))" } ?? "Done"
        case .skipped(let at): at.map { "Skipped at \(time($0))" } ?? "Skipped"
        case .notMarked: "Not marked"
        case .notDue: "Not due"
        case .waiting(let later):
            if let later, later > Date() {
                "Asks again at \(time(later))"
            } else if checkIn.startsAfterLastEvent {
                "Asks after the day's last event, until \(clock(checkIn.lastAsk))"
            } else {
                "Asks from \(clock(checkIn.start)) to \(clock(checkIn.lastAsk))"
            }
        }
    }

    /// "This month so far: 6 done, 1 skipped, 2 not marked".
    static func monthSummary(_ states: [CheckInState]) -> String {
        var done = 0, skipped = 0, notMarked = 0
        for state in states {
            switch state {
            case .done: done += 1
            case .skipped: skipped += 1
            case .notMarked: notMarked += 1
            case .waiting, .notDue: break
            }
        }
        return "This month so far: \(done) done, \(skipped) skipped, \(notMarked) not marked"
    }

    static func entry(_ entry: CheckInEntry) -> String {
        var text: String
        switch entry.outcome {
        case .done: text = entry.at.map { "Done at \(time($0))" } ?? "Done"
        case .skipped: text = entry.at.map { "Skipped at \(time($0))" } ?? "Skipped"
        case .notMarked: text = "Not marked"
        }
        if entry.asks > 0 { text += ", asked \(entry.asks == 1 ? "once" : "\(entry.asks) times")" }
        if entry.putOffs > 0 { text += ", put off \(entry.putOffs == 1 ? "once" : "\(entry.putOffs) times")" }
        if entry.addedLater { text += ". Added later" }
        return text
    }

    static func schedule(_ checkIn: CheckIn) -> String {
        let days: String
        switch checkIn.weekdays {
        case Set(1...7): days = "Every day"
        case Set(2...6): days = "Weekdays"
        default:
            days = CheckInEditor.weekdayOrder.filter(checkIn.weekdays.contains)
                .map { Calendar.current.shortWeekdaySymbols[$0 - 1] }.joined(separator: ", ")
        }
        let times = checkIn.startsAfterLastEvent
            ? "after the last event, until \(clock(checkIn.lastAsk))"
            : "\(clock(checkIn.start)) to \(clock(checkIn.lastAsk))"
        return "\(days), \(times)" + (checkIn.keepAsking ? ", keeps asking" : "") + (checkIn.finishesWithAlarm ? ", then an alarm" : "")
    }

    static func time(_ date: Date) -> String { date.formatted(.dateTime.hour().minute()) }

    static func clock(_ minutes: Int) -> String { time(CheckInEditor.date(minutes)) }

    static func date(_ stamp: String) -> Date? {
        let parts = stamp.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    static func day(_ stamp: String) -> String {
        date(stamp)?.formatted(.dateTime.weekday(.wide).day().month(.wide)) ?? stamp
    }
}
