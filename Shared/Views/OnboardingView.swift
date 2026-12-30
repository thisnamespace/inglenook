import InglenookCore
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// The walk-through that opens over Today on the first run: the promise, then one decision to a
/// screen, then what was chosen. Each choice is written as it is tapped, the way its own screen in
/// Settings writes it, so nothing is on that wasn't chosen (rules 1 and 3) and iOS asks for
/// calendars, reminders and notifications at the moment each is switched on. Nothing is ticked in
/// advance, and whose a calendar is is only suggested until Continue (Michael's decisions, 24 Dec
/// 2026). Finishing puts the first-run list on Home away. Closing part-way leaves it there.
///
/// Over Home a first run opens the short set-up in its place (`WhatIUseView`, 30 Dec 2026).
///
/// Opened from Settings it is the list of answers, each opening its own question, so changing one
/// doesn't mean walking all six.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.openURL) private var openURL
    /// True when opened from Settings: the summary is then a list of answers to open one by one.
    @State private var reviewing: Bool
    @State private var step: OnboardingStep
    /// True while one question is open from the list of answers. Done goes back to the list.
    @State private var single = false
    @State private var newName = ""
    @State private var nameProblem: String?
    /// The source iOS wouldn't let Inglenook read when it was chosen here.
    @State private var refused: ConnectorID?
    /// Whose each calendar and list is, as suggested and picked on the step. Saved by Continue,
    /// dropped by any other way out.
    @State private var drafts: [ConnectorID: PersonTagDraft] = [:]
    /// Skip was tapped under "Which one are you?". Only on screen: nothing is kept for it (rule 6).
    @State private var skippedOwner = false
    /// "See what you chose" is open on the last screen. Only on screen.
    @State private var showsChoices = false

    init(fromSettings: Bool = false) {
        _reviewing = State(initialValue: fromSettings)
        _step = State(initialValue: fromSettings ? .done : .welcome)
    }

    /// At the largest text sizes the question and a pinned Continue filled the screen, and every
    /// question could be passed without seeing a choice. There the header is a few words, what
    /// the choice is for goes under the choices, and Continue is the list's last row.
    private var compact: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        NavigationStack {
            Group {
                if step == .welcome {
                    WelcomeIntro { mainButton }
                } else {
                    Form {
                        Section {
                            QuestionHeader(progress: compact || single ? nil : step.progress, question: question,
                                           detail: compact ? nil : detail)
                        }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                        .lookRows()
                        choices
                        if compact, showsMainButton {
                            // A row, so it scrolls with the choices and never covers one.
                            Section {
                                mainButton.frame(maxWidth: .infinity)
                            }
                            .listRowBackground(Color.clear)
                            .lookRows()
                        }
                    }
                    // A new list for each question, so it opens at the top, on the choices, and
                    // not where the last one was scrolled to.
                    .id(step)
                    .lookPage()
                }
            }
            // The progress is in the bar at the largest sizes, where iOS keeps it small.
            .navigationTitle(compact && !single ? step.progress ?? "" : "")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if single {
                    ToolbarItem(placement: .cancellationAction) {
                        // Back to the answers, keeping no suggestion that wasn't confirmed.
                        Button("Back") { show(.done) }
                    }
                } else if let previous = step.previous, !(reviewing && step == .done) {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Back") { show(previous) }
                    }
                }
                if reviewing {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(step == .done ? "Done" : "Close") { dismiss() }
                    }
                } else if step != .done {
                    ToolbarItem(placement: .confirmationAction) {
                        // Leaves the first-run list on Home, to carry on from there.
                        Button("Finish later") { dismiss() }
                    }
                }
            }
            // The one prominent button, in reach under every question. The welcome carries its
            // own under the promise: there a line of the promise cut off by a bar fails the
            // audit's contrast check. The strip behind it is the page's own colour, in every look, as
            // the Ask bar's is: the system's edge effect drew it lighter than the page (design pass,
            // round 2). The button's own fill carries its label.
            .safeAreaBar(edge: .bottom) {
                if step != .welcome, !compact, showsMainButton {
                    mainButton
                        .padding(.horizontal, 32)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity)
                        .background(Brand.page)
                }
            }
        }
        // On an iPad a form-sized sheet left the largest text room for the question and little
        // more: Continue sat under its bottom edge. A page-sized one has the height. It is the
        // same at every size, since the accessibility audit steps the text size while it checks.
        .presentationSizing(.page)
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 600)
        #endif
        // A calendar called after someone named a moment ago is suggested as theirs, once the
        // source may be read and its calendars are in.
        .task(id: suggestKey) { suggest() }
        // On the first run, a lock part-way keeps the question and a name not yet added, and it
        // opens on them again after Face ID.
        .keepsPlaceOnLock { place in
            guard !reviewing else { return }
            let now = SetUpPlace(step: step, typedName: newName)
            if now.isWorthKeeping { place.setUp = now }
        }
        .onChange(of: model.reopenSetUp, initial: true) { _, kept in
            guard !reviewing, let kept else { return }
            step = kept.step
            newName = kept.typedName
            model.reopenSetUp = nil
        }
        #if DEBUG
        // UI test mode only: opens on the question a screenshot is wanted of, or on the answers.
        .onAppear {
            if AppModel.walkThroughShowsAnswersForTest {
                reviewing = true
                step = .done
            } else if let asked = AppModel.walkThroughStepForTest {
                step = asked
            }
        }
        #endif
    }

    private var question: String {
        if reviewing, step == .done { return "Your answers" }
        return compact ? step.shortQuestion : step.question
    }

    /// What the step is for, from the state as it stands, so it never says nothing is sent of a
    /// source a cloud brain may see.
    private var stateDetail: String {
        step.detail(policy: model.vault.policy, brains: model.vault.brainsInUse.map(\.kind))
    }

    private var detail: String {
        reviewing && step == .done ? "Tap an answer to change it." : stateDetail
    }

    /// The list of answers closes with Done in the bar, so it has no button of its own.
    private var showsMainButton: Bool { !(reviewing && step == .done) }

    /// Moves to another screen without Continue: a suggestion not confirmed is dropped.
    private func show(_ next: OnboardingStep) {
        drafts = [:]
        refused = nil
        single = false
        step = next
    }

    private var mainButton: some View {
        Button {
            // Continue takes what is set as the answer, so no tab asks the same thing again, and
            // keeps whose each calendar is as it shows.
            model.answer(step)
            if let id = source(of: step), let draft = drafts[id] { model.save(draft) }
            drafts = [:]
            if single {
                show(.done)
            } else if let next = step.next {
                step = next
            } else {
                model.update { $0.app.setupHidden = true }
                dismiss()
            }
        } label: {
            Text(mainTitle)
                .multilineTextAlignment(.center)
                // Grows downwards rather than being cut, at the very largest sizes.
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 440)
        }
        // Solid, not glass: a label on glass fails the contrast audit.
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .foregroundStyle(Brand.onTile)
        .controlSize(.large)
    }

    private var mainTitle: LocalizedStringKey {
        if single { return "Done" }
        switch step {
        case .welcome: return "Get started"
        case .done: return "Open Home"
        default: return "Continue"
        }
    }

    @ViewBuilder private var choices: some View {
        switch step {
        case .welcome: EmptyView()
        case .people: people
        case .calendars: access(.calendar)
        case .reminders: access(.reminders)
        case .briefing: briefing
        case .brain: brain
        case .lock: lock
        case .done:
            if reviewing { answers } else { summary }
        }
    }

    /// Under a question's choices: what holds while nothing is ticked, what the choice is for
    /// (at the largest sizes, where the header leaves it out), and where to change it later.
    private func under(_ step: OnboardingStep, also extra: String? = nil) -> some View {
        var lines: [String] = []
        if !model.vault.showsChoice(for: step), let until = step.untilChosen { lines.append(until) }
        if let extra { lines.append(extra) }
        if compact { lines.append(stateDetail) }
        if let later = step.changeLater { lines.append(later) }
        return FooterText(lines.joined(separator: " "))
    }

    private func source(of step: OnboardingStep) -> ConnectorID? {
        switch step {
        case .calendars: .calendar
        case .reminders: .reminders
        default: nil
        }
    }

    // MARK: Who is in the family

    private var people: some View {
        Group {
            Section {
                ForEach(model.vault.profiles.people) { profile in
                    Text(profile.name)
                }
                AddRow("Name", text: $newName, addLabel: "Add person") { addPerson() }
                if let nameProblem {
                    NoticeRow(nameProblem, kind: .problem)
                }
            } footer: {
                under(.people)
            }
            .lookRows()
            whichOne
        }
    }

    /// "Which one are you?" (Michael's decision, 24 Dec 2026). It sets the profile Settings,
    /// People calls "You are", and keeps nothing else (rule 6). It never limits what anyone sees.
    @ViewBuilder private var whichOne: some View {
        let vault = model.vault
        let offered = vault.ownerChoices
        if !offered.isEmpty {
            let mine = vault.chosenOwner
            Section {
                ForEach(offered) { person in
                    ChoiceRow(title: person.name, line: "", selected: mine?.id == person.id) {
                        skippedOwner = false
                        model.update { $0.chooseOwner(person.id) }
                    }
                }
                // Once someone is chosen there is nothing to skip: Settings, People changes it.
                if mine == nil {
                    ChoiceRow(title: "Skip", line: "Leave it for now.", selected: skippedOwner) {
                        skippedOwner = true
                    }
                }
            } header: {
                SectionHeader("Which one are you?")
            } footer: {
                FooterText(OnboardingStep.whichOneLine)
            }
            .lookRows()
        }
    }

    private func addPerson() {
        var book = model.vault.profiles
        do {
            try book.addProfile(named: newName)
            model.update { $0.profiles = book }
            newName = ""
            nameProblem = nil
        } catch {
            nameProblem = error.localizedDescription
        }
    }

    // MARK: Calendars and reminders

    private func access(_ id: ConnectorID) -> some View {
        let manifest = ConnectorManifest.manifest(for: id)
        let grant = model.vault.policy.grant(for: id)
        let step: OnboardingStep = id == .calendar ? .calendars : .reminders
        let ticked = model.vault.showsChoice(for: step)
        return Group {
            Section {
                ForEach(manifest.accessChoices, id: \.self) { level in
                    ChoiceRow(title: manifest.label(for: level),
                              line: OnboardingStep.choiceLine(level, reminders: id == .reminders, grant: grant),
                              note: .access(level, reminders: id == .reminders, policy: model.vault.policy,
                                            brains: model.vault.brainsInUse.map(\.kind)),
                              selected: ticked && grant.access == level) {
                        var next = grant
                        next.access = level
                        Task {
                            // iOS asks here, the first time. If it is refused the choice goes back to Off.
                            await model.setGrant(next, for: id)
                            refused = level > .off && model.vault.policy.grant(for: id).access == .off ? id : nil
                        }
                    }
                }
                if refused == id {
                    SystemRefusedRows(id: id)
                }
            } footer: {
                under(step)
            }
            .lookRows()
            if grant.access >= .read {
                whose(id)
            }
        }
    }

    /// What `suggest` waits on: the step, whether its source may be read, and how many calendars are in.
    private var suggestKey: String {
        guard let id = source(of: step) else { return step.rawValue }
        return "\(step.rawValue) \(model.titles(for: id).count)"
    }

    private func suggest() {
        guard let id = source(of: step) else { return }
        let titles = model.titles(for: id)
        guard !titles.isEmpty else {
            drafts[id] = nil
            return
        }
        var draft = drafts[id] ?? PersonTagDraft()
        draft.suggest(titles: titles, names: model.vault.profiles.people.map(\.name), existing: model.vault.personTags)
        drafts[id] = draft
    }

    /// Whose each calendar or list is, picked from the names already given. A match by title is
    /// shown as a suggestion, and the whole section is saved by Continue and by nothing else.
    @ViewBuilder private func whose(_ id: ConnectorID) -> some View {
        let names = model.familyNames
        let calendars = model.sources.calendars(for: id)
        let kept = model.vault.personTags
        let draft = drafts[id] ?? PersonTagDraft()
        if !names.isEmpty, !calendars.isEmpty {
            Section {
                ForEach(calendars) { calendar in
                    Picker(selection: Binding(
                        get: { draft.name(for: calendar.id, existing: kept) },
                        set: { name in
                            var next = drafts[id] ?? PersonTagDraft()
                            next.choose(name, for: calendar.id)
                            drafts[id] = next
                        })) {
                        Text("Everyone").tag(String?.none)
                        ForEach(names, id: \.self) { Text($0).tag(String?.some($0)) }
                    } label: {
                        Text(calendar.title)
                        if let suggested = draft.suggestion(for: calendar.id) {
                            Text("Suggested: \(suggested)")
                        }
                    }
                    // The value in the muted ink, as in Connections.
                    .tint(Brand.inkMuted)
                }
            } header: {
                SectionHeader(id == .reminders ? "Whose is each list?" : "Whose is each calendar?")
            } footer: {
                FooterText((id == .reminders
                            ? "A name puts the list's to-dos under that person in To do."
                            : "A name puts the calendar's events on that person's card on the Board, and in clashes.")
                           + " A suggestion comes from the \(id == .reminders ? "list" : "calendar")'s title. These are kept when you tap \(single ? "Done" : "Continue"), and only the name is kept, in Inglenook's vault on this device.")
            }
            .lookRows()
        }
    }

    // MARK: Outside the lock

    private var briefing: some View {
        let now = model.vault.briefing
        let ticked = model.vault.showsChoice(for: .briefing)
        return Section {
            ForEach(BriefingLevel.allCases, id: \.self) { level in
                ChoiceRow(title: level.label, line: OnboardingStep.briefingLine(level), note: .briefing(level),
                          selected: ticked && now.level == level) {
                    Task { await model.setBriefing(level: level, hour: now.hour, minute: now.minute) }
                }
            }
            // The time is part of the same answer, so it is here and not a trip to Settings.
            if now.level != .off {
                DatePicker("Morning notification", selection: Binding(
                    get: { Calendar.current.date(bySettingHour: now.hour, minute: now.minute, second: 0, of: Date()) ?? Date() },
                    set: { date in
                        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                        Task { await model.setBriefing(level: now.level, hour: parts.hour ?? 7, minute: parts.minute ?? 0) }
                    }
                ), displayedComponents: .hourAndMinute)
            }
            if model.notificationsDenied {
                NoticeRow("Notifications are off for Inglenook in the Settings app, so there's no morning notification. The widget and Siri still work.")
                #if os(iOS)
                // A link the user taps: it opens Inglenook's page in the Settings app and sends nothing (rule 1).
                Button("Open the Settings app") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                #endif
            }
        } footer: {
            under(.briefing)
        }
        .lookRows()
    }

    // MARK: The brain

    private var brain: some View {
        let kind = model.vault.brain.kind
        return Section {
            // One sentence that wraps, not a label and a value side by side: at the largest sizes
            // on an iPad the pair cut each other short.
            Text("Answers come from \(kind.noun).")
            ChoiceNoteText(line: kind.benefitLine, note: kind.note)
            if !model.brainAvailable {
                NoticeRow("This device can't run Apple's on-device brain. Inglenook still shows your day and adds things by hand.", kind: .note)
            }
            NavigationLink("Choose another brain") { BrainSettingsView() }
        } footer: {
            // Where a question goes is always said, whichever brain is set (rule 1).
            under(.brain, also: OnboardingStep.whatABrainIs + " "
                  + (kind == .onDevice ? "Apple's on-device brain sends nothing anywhere. " : "")
                  + OnboardingStep.otherBrains)
        }
        .lookRows()
    }

    // MARK: Locking

    private var lock: some View {
        let now = model.vault.app.lockAfter
        let ticked = model.vault.showsChoice(for: .lock)
        return Section {
            ForEach(LockDelay.allCases) { delay in
                ChoiceRow(title: delay.label, line: OnboardingStep.lockLine(delay), note: .lock(delay),
                          selected: ticked && now == delay) {
                    model.update {
                        $0.app.lockAfter = delay
                        $0.app.markAnswered(.lock)
                    }
                }
            }
        } footer: {
            under(.lock)
        }
        .lookRows()
    }

    // MARK: What was chosen

    /// The family's own day first, so the person sees Inglenook working on it, then what was
    /// chosen behind "See what you chose". The event is the one read live a moment ago, held in
    /// memory as Today holds it, and nothing of it is kept (rule 6).
    private var summary: some View {
        let vault = model.vault
        return Group {
            firstEvent
            Section {
                ForEach(ChosenEffects.rows(in: vault)) { row in
                    ValueRow(row.effect.label, value: row.value)
                }
            } header: {
                SectionHeader("What your choices can do")
            }
            .lookRows()
            Section {
                DisclosureGroup("See what you chose", isExpanded: $showsChoices) {
                    ForEach(OnboardingStep.questions) { asked in
                        ValueRow(asked.answerTitle, value: asked.answer(in: vault))
                    }
                }
            } footer: {
                FooterText("All of this can be changed in Settings, and this guide can be opened again from there.")
            }
            .lookRows()
            Section {
                Toggle("Show tips", isOn: Binding(
                    get: { vault.app.showTips },
                    set: { on in model.update { $0.app.showTips = on } }))
            } footer: {
                FooterText("Short lines under a list that say how it works. Switch them off once you know your way around.")
            }
            .lookRows()
        }
    }

    /// Today's first event still to come, or the next after today, with whose it is and any clash.
    /// With calendars off, it says so and offers the calendars question again, here.
    @ViewBuilder private var firstEvent: some View {
        if model.vault.policy.grant(for: .calendar).access >= .read {
            let now = Date()
            let shown = SetUpFirstEvent.pick(events: model.events, now: now, calendar: .current,
                                             namesOnCalendars: !model.vault.people.isEmpty)
            Section {
                if let lead = shown.lead {
                    Text(lead)
                }
                if let event = shown.event {
                    // Today's own row: whose it is, and any clash in words.
                    // "In 25 minutes" today; one on now already says so over it.
                    EventRow(event: event, countdown: event.start > now
                             ? DayTimeline.countdown(event, now: now, calendar: .current) : nil)
                        .accessibilityIdentifier("set-up-first-event")
                }
            } header: {
                SectionHeader(shown.heading)
            } footer: {
                FooterText((compact ? stateDetail + " " : "") + shown.footer)
            }
            .lookRows()
        } else {
            Section {
                Label {
                    Text(SetUpFirstEvent.calendarsOff)
                } icon: {
                    Image(systemName: "calendar.badge.exclamationmark").foregroundStyle(Brand.inkMuted)
                }
                // The same question as before, opened on its own: Done comes back here.
                Button("Choose for calendars") {
                    show(.calendars)
                    single = true
                }
            } header: {
                SectionHeader("Today")
            } footer: {
                if compact { FooterText(stateDetail) }
            }
            .lookRows()
        }
    }

    /// The guide as Settings opens it: each answer as it stands, opening its own question.
    private var answers: some View {
        let vault = model.vault
        return Group {
            Section {
                ForEach(OnboardingStep.questions) { asked in
                    Button {
                        show(asked)
                        single = true
                    } label: {
                        HStack(spacing: 12) {
                            ValueRow(asked.answerTitle, value: asked.answer(in: vault))
                            Image(systemName: "chevron.forward")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Brand.inkMuted)
                                .accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } footer: {
                FooterText((compact ? "Tap an answer to change it. " : "")
                           + "Each answer can also be changed on its own screen in Settings.")
            }
            .lookRows()
            Section {
                Button("Go through all six again") { show(.welcome) }
            }
            .lookRows()
        }
    }
}

/// The progress, the question as a display title, and what the choice is for. At the largest
/// text sizes it is the question alone, in a few words, so the choices show under it.
private struct QuestionHeader: View {
    let progress: String?
    let question: String
    let detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let progress {
                Text(progress)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Brand.inkMuted)
            }
            // Onboarding is one of the places a display title appears (docs/design/brand.md).
            Text(question)
                .font(BrandLook.shared.display(.title, weight: .semibold))
                // A long question wraps: the row was measured for fewer lines and cut it short.
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let detail {
                Text(detail)
                    .foregroundStyle(Brand.inkMuted)
                    // As the question above: measured for fewer lines, the row cut it short.
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, detail == nil ? 0 : 8)
    }
}

/// One choice of several: what it is, what it means in a line, and a tick on the one chosen.
struct ChoiceRow: View {
    let title: String
    let line: String
    /// What it can do and what it risks, on the walk-through.
    var note: ChoiceNote?
    var selected = false
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Color.primary)
                    if let note {
                        ChoiceNoteText(line: line, note: note)
                    } else if !line.isEmpty {
                        Text(line).font(.footnote).foregroundStyle(Brand.inkMuted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if selected {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// What a choice gives, then what it can do in words, such as "Only looks", and what it risks.
struct ChoiceNoteText: View {
    let line: String
    let note: ChoiceNote

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(line).foregroundStyle(Brand.inkMuted)
            // Full-strength ink and a heavier weight for the effect: never colour alone.
            Group {
                if note.effects.isEmpty {
                    Text(note.risk)
                } else {
                    Text("\(Text(note.label).fontWeight(.semibold).foregroundStyle(Color.primary)) \(note.risk)")
                }
            }
            .foregroundStyle(Brand.inkMuted)
        }
        .font(.footnote)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The mark, the name and the promise in three lines: the walk-through's first screen.
private struct WelcomeIntro<Start: View>: View {
    @ViewBuilder let start: Start
    private var symbols: [String] { ["lock.shield", "switch.2", "hand.tap"] }
    @ScaledMetric(relativeTo: .title2) private var iconWidth: CGFloat = 32
    /// The widest the welcome's lines go, scaled with the text. On an iPad's page-sized sheet and
    /// on the Mac the lines otherwise ran the sheet's full width, far from the mark above them.
    @ScaledMetric(relativeTo: .body) private var readingWidth: CGFloat = 520
    /// The list's width, and its height inside the bars, from outside it so the margins below
    /// can't change them.
    @State private var room: CGSize = .zero
    /// The height of the welcome itself, without the margins.
    @State private var contentHeight: CGFloat = 0
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    /// On an iPad and the Mac the welcome sits in the middle of the sheet, as a system welcome
    /// does. On an iPhone it starts at the top, as it did, so Get started stays where it was.
    private var centres: Bool {
        #if os(iOS)
        sizeClass == .regular
        #else
        true
        #endif
    }

    /// Half the room the welcome leaves, once its height is known, so it doesn't open low and jump.
    private var topMargin: CGFloat {
        guard centres, contentHeight > 0 else { return 0 }
        return max(0, ((room.height - contentHeight) / 2).rounded())
    }

    var body: some View {
        // A list, not a scroll view: each line is a row, so one cut off by the sheet's edge on
        // iPad is a row scrolled past the edge, and VoiceOver reads the lines one at a time.
        List {
            Group {
                VStack(spacing: 24) {
                    StillMark()
                        .padding(.top, 24)
                    VStack(spacing: 8) {
                        Text(OnboardingStep.welcome.question)
                            .font(BrandLook.shared.display(.largeTitle, weight: .semibold))
                            .multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)
                        Text(OnboardingStep.welcome.detail)
                            .foregroundStyle(Brand.inkMuted)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
                ForEach(Array(SetupStep.promise.enumerated()), id: \.offset) { index, line in
                    Label {
                        Text(line)
                    } icon: {
                        Image(systemName: symbols[index % symbols.count])
                            .font(.title2)
                            .foregroundStyle(.tint)
                            // One width for all three, so the lines start at the same place.
                            .frame(width: iconWidth)
                    }
                    .accessibilityElement(children: .combine)
                }
                Text("A few questions next, one to a screen. Each can be changed later.")
                    .foregroundStyle(Brand.inkMuted)
                start
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 10, leading: 32, bottom: 10, trailing: 32))
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        // Margins, not a frame, so the list still scrolls from the sheet's edges and a line past
        // the bottom is still a row scrolled past it.
        .contentMargins(.horizontal, max(0, (room.width - readingWidth) / 2), for: .scrollContent)
        .contentMargins(.top, topMargin, for: .scrollContent)
        // Whole points only. A list's rows settle their heights a fraction at a time, and each
        // fraction moved the margin, which moved the rows again: the welcome redrew without end.
        .onGeometryChange(for: CGSize.self) { proxy in
            CGSize(width: proxy.size.width.rounded(),
                   height: (proxy.size.height - proxy.safeAreaInsets.top - proxy.safeAreaInsets.bottom).rounded())
        } action: { room = $0 }
        // A scroll view's content size leaves out its margins, so setting the top one doesn't
        // feed back into it. A change under 2 points is left alone, for the same reason as above.
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height.rounded() } action: { _, height in
            if abs(height - contentHeight) >= 2 { contentHeight = height }
        }
        .lookPage()
    }
}

