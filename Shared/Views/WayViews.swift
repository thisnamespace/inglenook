import InglenookCore
import SwiftUI

// How we get there (Michael, 30 Dec 2026): said once, on an event's own screen, in Home, work and travel or in the
// conversation. A problem on the way is one line, only when there is one. Nothing asks for a way twice: an event with
// a place has one quiet row, and that is all.

/// On an event's screen: the way there, what is wrong on it, and the route in the maps app chosen in Home, work and travel.
struct WayRows: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let event: FamilyEvent

    private var place: String? { JourneyDestination(event: event)?.name }

    var body: some View {
        if let way = model.way(for: event) {
            let trouble = model.wayTrouble(for: event)
            Section {
                NavigationLink { WayForm(way: way) } label: {
                    Text(way.words.capitalisedFirst).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityHint("Opens it to change")
                .accessibilityIdentifier("event-way")
                if let trouble {
                    NoticeRow(WayNews.why(trouble, leavesSooner: model.leaveBy(for: event) != nil), kind: .warning)
                    ForEach(notes(trouble), id: \.self) { Text($0).font(.footnote).foregroundStyle(Brand.inkMuted) }
                }
                if way.isDrive, way.usualMinutes == nil, let seconds = model.travelSeconds(for: event) {
                    let minutes = Int((seconds / 60).rounded())
                    Button("Keep \(minutes) minutes as the usual drive") {
                        var kept = way
                        kept.setUsual(minutes)
                        Task { await model.keepWay(kept) }
                    }
                    .accessibilityHint("Inglenook then says when it is taking longer")
                }
                // The person's own tap, and never a channel: the link holds where to and, for Citymapper, by when.
                if let choice = model.directions(for: event).first {
                    Button("Open the route in \(choice.handOff.label)") { choice.open(openURL) }
                        .accessibilityIdentifier("event-way-open")
                }
            } header: {
                SectionHeader("How we get there")
            } footer: {
                if let trouble, !trouble.findings.isEmpty { WayCredit(sources: trouble.findings.map(\.check.source)) }
            }
            .lookRows()
        } else if let place, !event.isAllDay {
            Section {
                NavigationLink("How do you get there?") { WayForm(name: Self.short(place), event: event) }
                    .accessibilityHint("Say it once, and Inglenook can say when there's a problem on the way")
                    .accessibilityIdentifier("event-new-way")
            }
            .lookRows()
        }
    }

    /// Their own words about it, under their name.
    private func notes(_ trouble: WayTrouble) -> [String] {
        trouble.findings.compactMap { found in
            found.theirs.map { "\(found.check.source == .tflStatus ? "TfL" : "National Rail") says: \($0)" }
        }
    }

    /// "Leisure centre" from "Leisure centre, 12 Mill Lane": the name, and not the address.
    static func short(_ place: String) -> String {
        let first = place.split(separator: ",").first.map(String.init) ?? place
        return first.trimmingCharacters(in: .whitespaces)
    }
}

/// Whose data it is, as each asks to be named.
struct WayCredit: View {
    let sources: [ConnectorID]

    var body: some View {
        let named = [ConnectorID.tflStatus, .nationalRail].filter { sources.contains($0) }.compactMap { WayStatus.credit(for: $0) }
        if !named.isEmpty { FooterText(named.joined(separator: " ")) }
    }
}

/// One way, to say or to change. The steps show as they are typed, so what was understood is there to see.
struct WayForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private let existing: Way?
    private let event: FamilyEvent?
    @State private var name: String
    @State private var words: String
    /// Station codes by the station's name, from the way as it was and as typed here.
    @State private var codes: [String: String]
    @State private var londonBuses: Bool
    @State private var usual: Int?
    @State private var tells: Bool
    @State private var problem: String?
    @State private var hasOpened = false

    init(way: Way? = nil, name: String = "", event: FamilyEvent? = nil) {
        existing = way
        self.event = event
        _name = State(initialValue: way?.name ?? name)
        _words = State(initialValue: way?.words ?? "")
        let stations = (way?.steps ?? []).flatMap { [$0.from, $0.station] }.compactMap { $0 }
        _codes = State(initialValue: Dictionary(stations.compactMap { station in station.code.map { (station.name, $0) } }, uniquingKeysWith: { first, _ in first }))
        _londonBuses = State(initialValue: way?.londonBuses ?? false)
        _usual = State(initialValue: way?.usualMinutes)
        _tells = State(initialValue: way?.tells ?? false)
    }

    /// Every box on the form, kept across a lock and put back (`KeptTyped`).
    private struct Typed: Codable, Equatable {
        var name: String
        var words: String
        var codes: [String: String]
        var londonBuses: Bool
        var usual: Int?
        var tells: Bool
    }

    private var typed: Typed {
        get { Typed(name: name, words: words, codes: codes, londonBuses: londonBuses, usual: usual, tells: tells) }
        nonmutating set {
            name = newValue.name
            words = newValue.words
            codes = newValue.codes
            londonBuses = newValue.londonBuses
            usual = newValue.usual
            tells = newValue.tells
        }
    }

    var body: some View {
        let read = WayReader.steps(in: words)
        let drives = Way(name: "way", steps: read.steps)?.isDrive == true
        Form {
            Section {
                TextField("Such as ballet, work or the pool", text: $name, axis: .vertical)
                    .accessibilityLabel("Where to")
                    .accessibilityIdentifier("way-name")
            } header: {
                SectionHeader("Where to")
            } footer: {
                FooterText("A place, or something that comes round in your calendar. It's used for events with these words in the title or the place.")
            }
            .lookRows()

            Section {
                TextField("Such as the 43 bus, then walk", text: $words, axis: .vertical)
                    .accessibilityLabel("How we get there")
                    .accessibilityIdentifier("way-words")
                ForEach(Array(read.steps.enumerated()), id: \.offset) { item in
                    Label(item.element.words.capitalisedFirst, systemImage: item.element.symbol)
                }
                if let said = read.problem { NoticeRow(said, kind: .warning) }
                ForEach(Way.stationsWithNoCode(in: read.steps), id: \.self) { station in
                    TextField("Code for \(station), three letters", text: Binding(get: { codes[station] ?? "" }, set: { codes[station] = $0 }), axis: .vertical)
                        .plainInput()
                        .accessibilityLabel("Station code for \(station)")
                }
                if read.steps.contains(where: { $0.kind == .bus }) { Toggle("This is a London bus", isOn: $londonBuses) }
            } header: {
                SectionHeader("How")
            } footer: {
                FooterText("Drive, walk, cycle, a bus, a London line, or a train from one station to another. National Rail's site gives each station's three-letter code.")
            }
            .lookRows()

            if drives {
                Section {
                    Toggle("Say when the drive takes longer", isOn: Binding(get: { usual != nil }, set: { on in usual = on ? model.typicalDrive(to: event) : nil }))
                    if let minutes = usual {
                        Stepper(value: Binding(get: { minutes }, set: { usual = $0 }), in: Way.usualRange, step: 5) { Text("Usually \(minutes) minutes") }
                    }
                } footer: {
                    FooterText("One figure, kept here and nowhere else. Apple Maps' time with traffic is held against it, with leave-by times on in Travel, under your face on Home.")
                }
                .lookRows()
            }

            Section {
                Toggle("Tell me if my way there has a problem", isOn: $tells)
                if tells, model.vault.briefing.level == .off {
                    NoticeRow("Notifications are off while Show is Off in Notifications, under your face on Home.", kind: .warning)
                }
                if model.wayDesk.notificationsRefused { NoticeRow("Notifications are off for Inglenook in the Settings app.", kind: .warning) }
            } footer: {
                FooterText("Inglenook can only look while it's open: iOS doesn't let it look while it's locked. If it finds a problem then, a notification comes an hour and a half before the event, or sooner for a long journey, and says when it looked.")
            }
            .lookRows()

            WaySourcesSection(checks: checks(read.steps))

            if let problem {
                Section { NoticeRow(problem, kind: .problem) }.lookRows()
            }
            if let existing {
                Section {
                    Button("Delete this way", role: .destructive) {
                        model.deleteWay(existing.id)
                        dismiss()
                    }
                }
                .lookRows()
            }
        }
        .lookPage()
        .pushedTitle(existing == nil ? "A new way" : "How we get there")
        .wayOut(keeping: Binding(get: { typed }, set: { typed = $0 }), as: .way, of: existing?.id.uuidString, onAPage: true) { $0.name }
        .saveButton(missing: nil, identifier: "way-save", action: save)
        .onAppear {
            // Once, so that coming back from another screen doesn't undo a choice.
            guard !hasOpened else { return }
            hasOpened = true
            if existing == nil { londonBuses = model.isInLondon(event) }
        }
    }

    private func checks(_ steps: [WayStep]) -> [WayCheck] {
        guard let way = Way(name: "way", steps: steps.map { $0.withCodes(codes) }, londonBuses: londonBuses) else { return [] }
        return WayNews.checks(for: way)
    }

    private func save() {
        let read = WayReader.steps(in: words)
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            problem = "Say where to first."
            return
        }
        guard !read.steps.isEmpty else {
            problem = read.problem ?? "Say how you get there, such as the 43 bus, then walk."
            return
        }
        guard let way = Way(id: existing?.id ?? UUID(), name: name, steps: read.steps.map { $0.withCodes(codes) }, londonBuses: londonBuses,
                            usualMinutes: usual, tells: tells) else {
            problem = "That name can't be used. Try a word or two."
            return
        }
        problem = nil
        Task { await model.keepWay(way) }
        dismiss()
    }
}

/// The sources a way could use, with their screens a tap away, only while one is off.
private struct WaySourcesSection: View {
    @Environment(AppModel.self) private var model
    let checks: [WayCheck]

    var body: some View {
        let off = [ConnectorID.tflStatus, .nationalRail].filter { source in !model.wayOn(source) && checks.contains { $0.source == source } }
        if !off.isEmpty {
            Section {
                ForEach(off, id: \.self) { source in
                    SourceSettingsLink(id: source) { Text("Switch on \(ConnectorManifest.manifest(for: source).name)") }
                }
            } footer: {
                FooterText("Off until you choose. It is asked about the steps of your ways, and never told where home is, the event, who or why.")
            }
            .lookRows()
        }
    }
}

/// Home, work and travel, How we get there: each way, the two sources, and when it can look.
struct WaysView: View {
    @Environment(AppModel.self) private var model

    static func count(_ ways: Int) -> String { ways == 0 ? "None yet" : String(ways) }

    var body: some View {
        let ways = model.vault.ways.ways
        List {
            Section {
                ForEach(ways) { way in
                    NavigationLink { WayForm(way: way) } label: { WayLine(way: way) }
                }
                .onDelete { offsets in
                    for id in offsets.map({ ways[$0].id }) { model.deleteWay(id) }
                }
                NavigationLink("Add a way") { WayForm() }.accessibilityIdentifier("ways-add")
            } footer: {
                FooterText("Or just say it: \u{201C}We get to ballet on the 43 bus\u{201D}. Then ask \u{201C}How are the trains?\u{201D} or \u{201C}Any problems getting to work?\u{201D}")
            }
            .lookRows()

            Section {
                ForEach([ConnectorID.tflStatus, .nationalRail], id: \.self) { source in
                    SourceSettingsLink(id: source) { ValueRow(ConnectorManifest.manifest(for: source).name, value: model.wayOn(source) ? "On" : "Off") }
                }
                HowThisWorksLink(paragraphs: [
                    "Inglenook looks at the steps of the ways you go today, and no others. It can only look while it's open. iOS doesn't let it look while it's locked, so open it before you set off.",
                    "TfL covers the Tube, the Overground, the Elizabeth line, the DLR, trams and London's buses. It is sent a line's or a bus's name.",
                    "National Rail covers trains between two stations for the next two hours. It is sent the two stations' codes, with your own free key.",
                    "A drive uses Apple Maps' time with traffic, from Travel times, held against the usual you set.",
                    "Leave-by times move earlier when a delay is known. National Rail says how late trains are. TfL only says how bad it is, so Inglenook allows 10 minutes for minor delays and 20 for severe ones.",
                    "Home, the event, who is going and why are never sent, and no AI is shown your ways."
                ])
            } header: {
                SectionHeader("Problems on the way")
            } footer: {
                FooterText("You hear about a problem in the morning when you say Good morning, and see it on the event. Good service is only said if you ask.")
            }
            .lookRows()
        }
        .pushedTitle("How we get there")
        .lookPage()
    }
}

private struct WayLine: View {
    let way: Way

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(way.name.capitalisedFirst)
            Text(way.words.capitalisedFirst).font(.footnote).foregroundStyle(Brand.inkMuted)
            if let minutes = way.usualMinutes, way.isDrive {
                Text("Usually \(minutes) minutes").font(.footnote).foregroundStyle(Brand.inkMuted)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// What Inglenook knows: each way, and the National Rail key, with delete (rule 6).
struct WaysKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let book = model.vault.ways
        if book != .empty {
            Section {
                ForEach(book.ways) { way in
                    NavigationLink { WayForm(way: way) } label: { WayLine(way: way) }
                }
                if book.railKey != nil {
                    SourceSettingsLink(id: .nationalRail) { ValueRow("National Rail key", value: "Saved") }
                }
                if !book.ways.isEmpty { Button("Delete every way", role: .destructive) { model.deleteAllWays() } }
            } header: {
                SectionHeader("How we get there")
            } footer: {
                FooterText("What you said, and nothing about where home is. No AI sees it. Your National Rail key stays on this device and out of an encrypted copy.")
            }
            .lookRows()
        }
    }
}

/// Settings, Connections: TfL line status, or National Rail with the person's own key.
struct WaySourceView: View {
    @Environment(AppModel.self) private var model
    let id: ConnectorID
    @State private var key = ""
    @State private var problem: String?

    private var on: Bool { model.vault.policy.allows(.read, on: id) }
    private var isRail: Bool { id == .nationalRail }

    var body: some View {
        let manifest = ConnectorManifest.manifest(for: id)
        Form {
            Section {
                Toggle(isRail ? "Check trains with National Rail" : "Check lines and London buses with TfL", isOn: Binding(
                    get: { on },
                    set: { on in Task { await model.setGrant(Grant(access: on ? .read : .off), for: id) } }))
                    .accessibilityIdentifier("way-source-on")
                if isRail, on, model.vault.ways.railKey == nil { NoticeRow("This needs your own free key, below.", kind: .warning) }
                ForEach(manifest.hosts, id: \.self) { AddressRow("Goes to", address: $0) }
            } footer: {
                FooterText(isRail
                    ? "Off until you switch it on. It is sent the codes of the two stations in a way, and your key. Never home, the event, who is going or why."
                    : "Off until you switch it on. It is sent the name of one line or bus at a time. Never home, the event, who is going or why.")
            }
            .lookRows()
            if isRail { keySection }
            ForEach(problems, id: \.self) { words in
                Section { NoticeRow(words, kind: .problem) }.lookRows()
            }
            Section {
                NavigationLink("How we get there") { WaysView() }
            } footer: {
                WayCredit(sources: [id])
            }
            .lookRows()
        }
        .pushedTitle(manifest.name)
        .lookPage()
    }

    /// What the last look came to, each once.
    private var problems: [String] {
        Array(Set(model.wayDesk.problems.filter { $0.key.source == id }.values)).sorted()
    }

    private var keySection: some View {
        Section {
            if model.vault.ways.railKey != nil {
                ValueRow("Your key", value: "Saved")
                Button("Delete the key", role: .destructive) { _ = model.saveRailKey(nil) }
            } else {
                SecureField("Consumer key", text: $key)
                    .plainInput()
                    .accessibilityLabel("Your National Rail consumer key")
                Button("Save key") {
                    problem = model.saveRailKey(key) ? nil : "That isn't a key. Copy the whole of the Consumer key, with no spaces."
                    if problem == nil { key = "" }
                }
                .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let problem { NoticeRow(problem, kind: .problem) }
            HowThisWorksLink("How to get a key", paragraphs: [
                "It is free, and takes a few minutes on a computer or in a browser here.",
                "1. Open raildata.org.uk and tap Register. Choose the option for someone who isn't with a company.",
                "2. Confirm your email address and set up the second step for signing in.",
                "3. Search the data for Live Departure Board, open it and subscribe.",
                "4. When the subscription is approved, open it, choose Specification, and copy the Consumer key. Not the Consumer secret.",
                "5. Paste it here and tap Save key."
            ])
            if let site = URL(string: WayStatus.railKeySite) { Link("Open raildata.org.uk", destination: site) }
        } header: {
            SectionHeader("Your National Rail key")
        } footer: {
            FooterText("Kept in Inglenook's encrypted vault on this device only, and sent only to National Rail's data service.")
        }
        .lookRows()
    }
}

/// Under a turn about a way: the way to change, a source to switch on, and whose data it was.
struct WayTurnRows: View {
    @Environment(AppModel.self) private var model
    let turn: WayTurn

    var body: some View {
        if let id = turn.way, let way = model.vault.ways.way(id) {
            NavigationLink { WayForm(way: way) } label: { WayLine(way: way) }
                .accessibilityHint("Opens it to change")
        }
        if let off = turn.off, !model.wayOn(off) {
            SourceSettingsLink(id: off) { Text("Open \(ConnectorManifest.manifest(for: off).name)") }
        }
        if !turn.asked.isEmpty {
            WayCredit(sources: turn.asked).font(.footnote)
        }
    }
}

/// The first way's screen, for a shot (`SettingsScreen`).
struct FirstWayScreen: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let way = model.vault.ways.ways.first { WayForm(way: way) }
    }
}
