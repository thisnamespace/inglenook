import InglenookCore
import SwiftUI

// A whole day out on one card (Michael, 30 Dec 2026): when to leave, how to get there, where to park, lunch, the
// weather, what to take and what it may cost, then one tap to go with it. What isn't known is said, once.

/// The day itself, as rows of a section.
struct DayOutRows: View {
    @Environment(AppModel.self) private var model
    let day: DayOut
    let onGo: () -> Void
    let onPass: (OutingPass.Reason) -> Void
    let onNote: (String) -> Void
    @State private var newThing = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(day.place.name).font(.title3.bold()).accessibilityAddTraits(.isHeader)
            Text("\(day.place.kind.label). \(day.mode.words(day.minutes).capitalisedFirst).").foregroundStyle(Brand.inkMuted)
            if let why = day.reasons.first { Label(why, systemImage: "checkmark").foregroundStyle(Brand.tileInk) }
            Text(DayOutWords.order(day.times, calendar: .current)).font(.headline)
            ForEach(day.times.notes, id: \.self) { Text($0 + ".").foregroundStyle(Brand.inkMuted) }
            if let parking = DayOutWords.parking(day) { line(parking, "parkingsign") }
            ForEach(DayOutWords.food(day), id: \.self) { line($0, "fork.knife") }
            if let weather = DayOutWords.weather(day) { line(weather, day.weather.day?.symbol ?? "cloud") }
            if let wet = DayOutWords.wetDay(day) { line(wet, "umbrella") }
            cost
        }
        .padding(.vertical, 4)
        if day.weather.day != nil { AppleWeatherLink() }
        Button(goTitle, action: onGo)
            .font(.headline)
            .disabled(isDone)
            .accessibilityLabel("\(goTitle): \(day.place.name)")
            .accessibilityIdentifier("day-out-go")
        DirectionsMenu(event: place, fillsRow: true)
        DisclosureGroup("What to take") {
            ForEach(model.packList(for: day), id: \.self) { thing in
                HStack {
                    Text(thing).frame(maxWidth: .infinity, alignment: .leading)
                    Button { model.update { $0.outings.leave(thing, from: day.place.kind) } } label: {
                        Image(systemName: "minus.circle").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Take \(thing) off the list")
                }
            }
            AddRow("Something else", text: $newThing, addLabel: "Add to what to take", fieldLabel: "Something else to take") {
                model.update { $0.outings.take(newThing, to: day.place.kind) }
                newThing = ""
            }
        }
        .accessibilityHint("Your changes are kept for the next \(day.place.kind.label.lowercased())")
        if day.suitsAPicnic, model.dayOuts.picnics[day.id] == nil {
            Button("Take a picnic: add it to the shopping list") { onNote(model.shopForPicnic(day)) }
        }
        prices
        if let site = day.cost?.prices.booking ?? day.site {
            Link(day.cost?.prices.booking == nil ? "Open their website" : "Open their booking page", destination: site)
                .accessibilityHint("Inglenook never books anything")
        }
        Menu {
            ForEach(OutingPass.Reason.allCases) { reason in Button(reason.label) { onPass(reason) } }
        } label: {
            Text("Not this one").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .accessibilityLabel("Not \(day.place.name)")
    }

    private var isDone: Bool {
        guard let chosen = model.dayOuts.chosen, chosen.id == day.id else { return false }
        return chosen.event != nil || !model.canWriteCalendar
    }

    /// Planned aloud already, all that is left is the calendar, which needs this tap.
    private var goTitle: String {
        if isDone { return "Planned" }
        return model.dayOuts.chosen?.id == day.id ? "Add to the calendar" : "Go with this one"
    }

    /// For Directions, which takes an event: only its place is read.
    private var place: FamilyEvent {
        FamilyEvent(id: day.id, title: day.place.name, start: day.times.arrive, end: day.times.goHome, isAllDay: false, calendarID: "", calendarTitle: "",
                    location: day.place.name, place: day.place.point)
    }

    private func line(_ words: String, _ symbol: String) -> some View {
        Label {
            Text(words).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(Brand.inkMuted).accessibilityHidden(true)
        }
    }

    @ViewBuilder private var cost: some View {
        if let cost = day.cost {
            line(cost.lines(under: model.vault.outings.wishes.keepUnderPence, now: Date(), calendar: .current).joined(separator: " "), "sterlingsign")
        } else {
            line(DayOutWords.costUnknown(day), "sterlingsign")
        }
    }

    /// Prices are a web search, so they are looked up for one place, on a tap.
    @ViewBuilder private var prices: some View {
        if day.cost == nil {
            if model.webSearchProblem != nil {
                SourceSettingsLink(id: .webSearch) { Text("Prices need web search. Open Web search") }
            } else {
                Button(model.dayOuts.pricing.contains(day.id) ? "Looking" : "Check prices and opening times") { Task { await model.checkPrices(for: day.id) } }
                    .disabled(model.dayOuts.pricing.contains(day.id))
                    .accessibilityHint("Searches the web for the place's name and the day. It never says who is going.")
                    .accessibilityIdentifier("day-out-prices")
            }
            if let note = model.dayOuts.priceNotes[day.id] { NoticeRow(note, kind: .warning) }
        }
    }
}

/// Something small, with the same shape.
struct SmallDayRows: View {
    @Environment(AppModel.self) private var model
    let small: SmallDay
    let onGo: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(small.title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
            Text("\(small.start.formatted(date: .omitted, time: .shortened)), about \(FindATime.lengthLabel(minutes: small.minutes)). Free.").foregroundStyle(Brand.inkMuted)
            if let because = small.because { Label(because, systemImage: "checkmark").foregroundStyle(Brand.tileInk) }
            if !small.need.isEmpty { Text("You need: \(small.need.joined(separator: ", ")).") }
            if let check = small.check { Text(check).foregroundStyle(Brand.inkMuted) }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        if model.canWriteCalendar {
            let isDone = model.dayOuts.chosen?.id == small.id
            Button(isDone ? "Planned" : "Add to the calendar", action: onGo)
                .disabled(isDone)
                .accessibilityLabel("Add \(small.title) to the calendar")
        }
    }
}

/// How the family likes to go, closed until it is wanted: it is set once and remembered.
struct DayOutWishesSection: View {
    @Environment(AppModel.self) private var model
    @State private var under = ""

    var body: some View {
        let wishes = model.vault.outings.wishes
        Section {
            DisclosureGroup("How you like to go") {
                Picker("Getting there", selection: Binding(get: { model.dayOutMode }, set: { mode in alter { $0.mode = mode } })) {
                    ForEach(TravelMode.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                TextField("Keep it under, such as £40", text: $under)
                    .accessibilityLabel("Keep it under, in pounds")
                    .onSubmit(saveUnder)
                    .savesAsItGoes(saveUnder)
                DatePicker("Lunch at", selection: time(wishes.lunchAt ?? DayOutWishes.usualLunch) { minutes in alter { $0.lunchAt = minutes } }, displayedComponents: .hourAndMinute)
                Toggle("Home for tea", isOn: Binding(get: { wishes.teaAt != nil }, set: { on in alter { $0.teaAt = on ? 17 * 60 : nil } }))
                if let tea = wishes.teaAt {
                    DatePicker("Tea at", selection: time(tea) { minutes in alter { $0.teaAt = minutes } }, displayedComponents: .hourAndMinute)
                }
            }
        } footer: {
            FooterText("Naps and bedtimes are on each child's page in Settings, People and invites.")
        }
        .lookRows()
        .onAppear { under = wishes.keepUnderPence.map { Price.pounds($0) } ?? "" }
        // Set somewhere else, such as by a guide, so leaving this page doesn't put the old one back.
        .onChange(of: wishes.keepUnderPence) { _, new in
            if DayOutWishes.pence(typed: under) != new { under = new.map { Price.pounds($0) } ?? "" }
        }
    }

    private func alter(_ change: (inout DayOutWishes) -> Void) { model.update { change(&$0.outings.wishes) } }

    private func saveUnder() {
        let pence = DayOutWishes.pence(typed: under)
        guard pence != model.vault.outings.wishes.keepUnderPence else { return }
        alter { $0.keepUnderPence = pence }
    }

    private func time(_ minutes: Int, _ save: @escaping (Int) -> Void) -> Binding<Date> {
        Binding(get: { CheckInEditor.date(minutes) }, set: { save(CheckInEditor.minutes($0)) })
    }
}

/// On a child's page: when they usually nap and go to bed, so a day out goes round them.
struct RoutineSection: View {
    @Environment(AppModel.self) private var model
    let profile: FamilyProfile

    var body: some View {
        Section {
            Toggle("Has a nap", isOn: Binding(get: { profile.nap != nil }, set: { on in alter { $0.nap = on ? NapTime() : nil } }))
            if let nap = profile.nap {
                DatePicker("Nap at", selection: Binding(get: { CheckInEditor.date(nap.start) }, set: { date in alter { $0.nap?.start = CheckInEditor.minutes(date) } }),
                           displayedComponents: .hourAndMinute)
                Picker("For about", selection: Binding(get: { nap.minutes }, set: { minutes in alter { $0.nap?.minutes = minutes } })) {
                    ForEach(NapTime.lengths, id: \.self) { Text(FindATime.lengthLabel(minutes: $0)).tag($0) }
                }
            }
            Toggle("Has a bedtime", isOn: Binding(get: { profile.bedtime != nil }, set: { on in alter { $0.bedtime = on ? 19 * 60 : nil } }))
            if let bedtime = profile.bedtime {
                DatePicker("Bedtime at", selection: Binding(get: { CheckInEditor.date(bedtime) }, set: { date in alter { $0.bedtime = CheckInEditor.minutes(date) } }),
                           displayedComponents: .hourAndMinute)
            }
        } header: {
            SectionHeader("Their day")
        } footer: {
            FooterText("Only used to fit days out round them. No AI sees it.")
        }
        .lookRows()
    }

    private func alter(_ change: (inout FamilyProfile) -> Void) {
        model.update { vault in
            guard let index = vault.profiles.people.firstIndex(where: { $0.id == profile.id }) else { return }
            change(&vault.profiles.people[index])
        }
    }
}

/// On Home, the evening before and that morning: where to, when to leave and how much is still to go in. The list opens.
struct HomePackingCard: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door
    let card: HomeCard?
    let now: Date

    var body: some View {
        if let outing = model.outingToPack(now: now), let pack = outing.pack {
            let left = pack.count { !$0.isIn }
            let leave = outing.leaveAt.map { [HomeNoteLine(words: "Leave at \(CheckInText.clock($0))")] } ?? []
            HomeNoteCard(card, title: "To take to \(outing.place.name)",
                     lines: leave + [HomeNoteLine(words: left == 0 ? "Everything is in the bag." : "\(left) still to go in")],
                     identifier: "home-packing", open: { door.page = .packing })
        }
    }
}

/// What to take, ticked as it goes in the bag.
struct PackingPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            if let outing = model.outingToPack(now: HomeClock.now), let pack = outing.pack {
                Section {
                    if let leave = outing.leaveAt { Text("Leave at \(CheckInText.clock(leave))").font(.headline) }
                    ForEach(pack) { item in
                        Button { model.update { $0.outings.pack(item.id, !item.isIn, for: outing.id) } } label: {
                            Label {
                                Text(item.name).foregroundStyle(item.isIn ? Brand.inkMuted : Color.primary)
                            } icon: {
                                Image(systemName: item.isIn ? "checkmark.circle.fill" : "circle").foregroundStyle(item.isIn ? Color.accentColor : Brand.inkMuted)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.name)
                        .accessibilityValue(item.isIn ? "In the bag" : "Not in the bag")
                    }
                } header: {
                    SectionHeader("To take to \(outing.place.name)")
                }
                .lookRows()
            } else {
                Section { Text("There is nothing to pack.") }.lookRows()
            }
        }
        .pushedTitle("What to take")
        .lookPage()
    }
}

/// The family's own changes to what to take, to see and take away (rule 6).
struct OutingPacksSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let packs = model.vault.outings.packs
        if !packs.isEmpty {
            Section {
                ForEach(packs) { pack in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pack.kind.label)
                        if !pack.added.isEmpty { Text("You added: \(pack.added.joined(separator: ", "))").font(.footnote).foregroundStyle(Brand.inkMuted) }
                        if !pack.leftOut.isEmpty { Text("You took off: \(pack.leftOut.joined(separator: ", "))").font(.footnote).foregroundStyle(Brand.inkMuted) }
                    }
                    .accessibilityElement(children: .combine)
                }
                .onDelete { offsets in
                    let kinds = offsets.map { packs[$0].kind }
                    model.update { vault in kinds.forEach { vault.outings.forgetPack($0) } }
                }
            } header: {
                SectionHeader("Your changes to what to take")
            } footer: {
                FooterText("Delete one to go back to Inglenook's own list.")
            }
            .lookRows()
        }
    }
}
