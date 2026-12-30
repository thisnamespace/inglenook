import InglenookCore
import SwiftUI

// The sticker charts on the children's frames at home (30 Dec 2026), for an adult's own linked phone. Read from the home
// when they are looked at, and nothing is kept here. One child at a time: the list is names and no more, and nothing says
// what wasn't done. These chores are the frame's own, not those in Reminders, and each screen says so.

/// The ways in, under Control and at the top of Rooms. Each is left out once the home has said this phone may not have it.
struct HomeExtrasLinks: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let home = model.homeControl.home
        if home?.hasCharts ?? true { NavigationLink("Sticker charts") { HomeChartsView() } }
        if home?.hasStays ?? true { NavigationLink("Warm a room for a stay") { HomeStaysView() } }
        if home?.hasPins ?? true { NavigationLink("Pin a picture at home") { HomePinsView() } }
    }
}

/// What the last change did, why the home couldn't be read, and Look again.
struct HomeExtrasStatus: View {
    @Environment(AppModel.self) private var model
    let isRead: Bool
    let look: @MainActor () async -> Void

    var body: some View {
        let session = model.homeExtras
        Section {
            if let note = session.note { NoticeRow(note.words, kind: note.failed ? .problem : .done) }
            if !model.vault.homeControlOn {
                NoticeRow("Control of your home is off on this phone. Switch it on in Settings, Home Assistant.")
            } else if let problem = session.problem {
                NoticeRow(problem, kind: .warning)
            } else if !isRead {
                NoticeRow("Asking your home.")
            }
            Button(session.reading ? "Asking your home" : "Look again") { Task { await look() } }
                .disabled(session.reading || session.busy || !model.vault.homeControlOn)
        }
        .lookRows()
    }
}

/// Whose chart to look at. With one child, theirs.
struct HomeChartsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let charts = model.homeExtras.charts
        Group {
            if let charts, charts.children.count == 1, let only = charts.children.first {
                HomeChartView(childID: only.id)
            } else {
                Form {
                    HomeExtrasStatus(isRead: charts != nil) { await model.readCharts() }
                    if let charts {
                        if charts.children.isEmpty {
                            Section {
                                EmptyState(title: "No charts at home", systemImage: "face.smiling",
                                           message: "A child's frame is set up in Home Assistant. Once there's one, its chart shows here.")
                            }
                            .lookRows()
                        } else {
                            Section {
                                ForEach(charts.children) { child in
                                    NavigationLink(child.name) { HomeChartView(childID: child.id) }
                                }
                            } header: {
                                SectionHeader("Whose chart")
                            } footer: {
                                FooterText("The frames at home. Their chores and stickers are kept by your home, apart from the chores in Reminders and Inglenook's own stars.")
                            }
                            .lookRows()
                        }
                        Section { NavigationLink("The family's own stickers") { HomeOwnStickersView() } }.lookRows()
                    }
                }
                .pushedTitle("Sticker charts")
                .lookPage()
                .refreshable { await model.readCharts() }
            }
        }
        .task { if model.homeExtras.charts == nil { await model.readCharts() } }
    }
}

/// One child's chart: the way to their present, a day's chores and what can be changed.
struct HomeChartView: View {
    @Environment(AppModel.self) private var model
    let childID: String
    @State private var dayPicked: String?
    @State private var choosing: Choosing?
    @State private var handingOver = false

    struct Choosing: Identifiable {
        let row: HomeChart.Row
        let day: String
        var id: String { day + row.text }
    }

    var body: some View {
        let session = model.homeExtras
        let chart = session.charts?.chart(childID)
        Form {
            HomeExtrasStatus(isRead: chart != nil || session.charts != nil) { await model.readCharts() }
            if let charts = session.charts, let chart {
                path(chart, charts)
                day(chart)
                choices(chart, charts)
            } else if session.charts != nil {
                Section { NoticeRow(HomeResult(ok: false, why: "no_such_child").words) }.lookRows()
            }
        }
        .pushedTitle(chart.map { "\(Possessive.of($0.name)) frame" } ?? "Sticker chart")
        .lookPage()
        .refreshable { await model.readCharts() }
        .sheet(item: $choosing) { choosing in
            HomeStickerChooser(childID: childID, row: choosing.row, day: choosing.day).talksInFront()
        }
    }

    private func path(_ chart: HomeChart, _ charts: HomeCharts) -> some View {
        Section {
            HomeStickerPath(chart: chart, charts: charts).padding(.vertical, 4)
            if chart.isEarned {
                Button("They've had their present", systemImage: "gift") { handingOver = true }
                    .disabled(model.homeExtras.busy)
                    .confirmationDialog("\(chart.name) has had \(chart.present?.name ?? "their present")?", isPresented: $handingOver, titleVisibility: .visible) {
                        Button("Yes, start the next one") {
                            Task { await model.changeCharts(.given(child: chart.id), said: "On to the next one.") }
                        }
                    } message: {
                        Text("The stickers that earned it come off the frame, and any extra ones carry over.")
                    }
            }
        } header: {
            SectionHeader("Stickers")
        }
        .lookRows()
    }

    /// Today, or a day earlier this week if there was no phone to hand.
    private func day(_ chart: HomeChart) -> some View {
        let day = dayPicked.flatMap { chart.openDays.contains($0) ? $0 : nil } ?? chart.today
        let rows = chart.rows(on: day)
        return Section {
            if chart.openDays.count > 1 {
                Picker("Day", selection: Binding(get: { day }, set: { dayPicked = $0 })) {
                    ForEach(chart.openDays.reversed(), id: \.self) { Text($0 == chart.today ? "Today" : HomeLinkFridge.dayText($0, calendar: .current)).tag($0) }
                }
            }
            if rows.isEmpty { Text("No chores on this chart yet.").foregroundStyle(Brand.inkMuted) }
            ForEach(rows) { row in
                HomeChartRow(row: row, spoken: row.sticker.map { model.homeExtras.charts?.spoken($0, pack: StickerArt.pack) ?? "star" },
                             isBusy: model.homeExtras.busy) {
                    choosing = Choosing(row: row, day: day)
                } takeBack: {
                    Task { await model.changeCharts(.takeBack(child: chart.id, chore: row.text, day: day), said: "Taken back.") }
                }
            }
        } header: {
            SectionHeader("Chores on the frame")
        } footer: {
            FooterText("These are the chores on \(Possessive.of(chart.name)) frame, kept by your home. They aren't the ones in Reminders, and a sticker here gives no star in Inglenook.")
        }
        .lookRows()
    }

    private func choices(_ chart: HomeChart, _ charts: HomeCharts) -> some View {
        Section {
            NavigationLink("Change the chores") { HomeChoresView(childID: chart.id) }
            NavigationLink("Presents") { HomePresentsView(childID: chart.id) }
            Picker("Theme", selection: Binding(get: { chart.theme }, set: { theme in
                Task { await model.changeCharts(.theme(child: chart.id, theme), said: "The theme is changed.") }
            })) {
                if !charts.themes.contains(chart.theme) { Text("Not known").tag(chart.theme) }
                ForEach(charts.themes, id: \.self) { Text(StickerTheme(rawValue: $0)?.label ?? $0.capitalized).tag($0) }
            }
            .disabled(model.homeExtras.busy)
            NavigationLink("The family's own stickers") { HomeOwnStickersView() }
        } header: {
            SectionHeader("Change the frame")
        }
        .lookRows()
    }
}

/// One chore on one day, with its sticker if it has one. Without one it is only a chore.
private struct HomeChartRow: View {
    let row: HomeChart.Row
    let spoken: String?
    let isBusy: Bool
    let choose: () -> Void
    let takeBack: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                if let sticker = row.sticker { HomeStickerPicture(name: sticker).frame(width: 44, height: 44) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.text).font(.headline).fixedSize(horizontal: false, vertical: true)
                    if !about.isEmpty { Text(about).font(.footnote).foregroundStyle(Brand.inkMuted).fixedSize(horizontal: false, vertical: true) }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([row.text, spoken, about.isEmpty ? nil : about].compactMap { $0 }.joined(separator: ", "))
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { buttons }
                VStack(alignment: .leading, spacing: 10) { buttons }
            }
            .disabled(isBusy)
        }
        .padding(.vertical, 4)
    }

    private var about: String {
        if !row.isOnTheChart { return "Not on the frame now" }
        return row.many > 1 ? "\(row.many) stickers" : ""
    }

    @ViewBuilder private var buttons: some View {
        if row.isOnTheChart, row.sticker == nil || !row.often || row.takesAnother {
            let title = row.sticker == nil ? "Choose a sticker" : row.often ? "Give another" : "Change it"
            Button(title, action: choose)
                .buttonStyle(.bordered)
                .accessibilityLabel("\(title), \(row.text)")
        }
        if row.sticker != nil {
            Button("Take back", action: takeBack)
                .buttonStyle(.bordered)
                .accessibilityLabel("Take back, \(row.text)")
        }
    }
}

/// A sticker as the frame draws it: from the pack, one of the family's own, or a star for one nobody knows. Says nothing to
/// VoiceOver: what it is on does.
struct HomeStickerPicture: View {
    @Environment(AppModel.self) private var model
    let name: String

    var body: some View {
        let session = model.homeExtras
        let isOwn = session.charts?.own.contains { $0.id == name } == true
        Group {
            if StickerArt.pack.knows(name) {
                StickerPicture(name: name)
            } else if isOwn, let picture = session.pictures[name] {
                Image(decorative: picture, scale: 1).resizable().interpolation(.medium).scaledToFit()
            } else {
                Image(systemName: "star.fill").resizable().scaledToFit().padding(4).foregroundStyle(Brand.brass)
            }
        }
        .accessibilityHidden(true)
        .task(id: name) { if isOwn { await model.readOwnSticker(name) } }
    }
}

/// The stickers on the way to a present: a spot for each it takes, filled in order.
private struct HomeStickerPath: View {
    let chart: HomeChart
    let charts: HomeCharts
    @ScaledMetric(relativeTo: .title3) private var spot: CGFloat = 44

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(chart.pathLine).font(.title3).fixedSize(horizontal: false, vertical: true)
            let side = min(spot, 68)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: side), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(0..<chart.goal, id: \.self) { place in
                    ZStack {
                        Circle().fill(Brand.tileWash)
                        if chart.path.indices.contains(place) { HomeStickerPicture(name: chart.path[place]) }
                    }
                    .frame(width: side, height: side)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(chart.pathLine)
    }
}

/// Every sticker the home can draw, those picked most first. One tap gives it.
private struct HomeStickerChooser: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let childID: String
    let row: HomeChart.Row
    let day: String

    var body: some View {
        let charts = model.homeExtras.charts
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 8) {
                    Text(row.text)
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    if let charts {
                        let liked = (charts.chart(childID)?.liked ?? []).filter(charts.draws)
                        if !liked.isEmpty { group("Favourites", liked, charts) }
                        if !charts.own.isEmpty { group("The family's own", charts.own.map(\.id), charts) }
                        ForEach(StickerArt.pack.groups) { group($0.name, $0.stickers.filter(charts.draws), charts) }
                    }
                }
                .padding(16)
            }
            .background(Brand.page)
            .navigationTitle("Choose a sticker")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 620)
        #endif
    }

    @ViewBuilder private func group(_ title: String, _ stickers: [String], _ charts: HomeCharts) -> some View {
        if !stickers.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Brand.inkMuted)
                    .padding(.top, 12)
                    .accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 80), spacing: 12)], spacing: 12) {
                    ForEach(stickers, id: \.self) { sticker in
                        Button { give(sticker) } label: {
                            HomeStickerPicture(name: sticker).padding(4).frame(maxWidth: .infinity).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(charts.spoken(sticker, pack: StickerArt.pack))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func give(_ sticker: String) {
        guard !model.homeExtras.busy else { return }
        dismiss()
        Task { await model.changeCharts(.give(child: childID, chore: row.text, sticker: sticker, day: day), said: "It's on the frame.") }
    }
}

/// Which chores are on the frame, and which earn a sticker each time.
struct HomeChoresView: View {
    @Environment(AppModel.self) private var model
    let childID: String
    @State private var lines: [Line] = []
    /// What the lines were filled from, so a change at home fills them again.
    @State private var filledFrom: [String]?

    private struct Line: Identifiable {
        let id = UUID()
        var text: String
    }

    var body: some View {
        let session = model.homeExtras
        let chart = session.charts?.chart(childID)
        Form {
            HomeExtrasStatus(isRead: chart != nil) { await model.readCharts() }
            if let chart {
                Section {
                    ForEach($lines) { $line in
                        TextField("A chore", text: $line.text, axis: .vertical).accessibilityLabel("A chore")
                    }
                    .onDelete { lines.remove(atOffsets: $0) }
                    .onMove { lines.move(fromOffsets: $0, toOffset: $1) }
                    if lines.count < HomeChartChange.mostChores {
                        Button("Add a chore", systemImage: "plus") { lines.append(Line(text: "")) }
                    }
                    Button("Put these on the frame") {
                        Task { await model.changeCharts(.chores(child: chart.id, wanted), said: "The frame has its new chores.") }
                    }
                    .disabled(session.busy || wanted.isEmpty || wanted == chart.chores.map(\.text))
                } header: {
                    SectionHeader("On \(Possessive.of(chart.name)) frame")
                } footer: {
                    FooterText("Up to \(HomeChartChange.mostChores). Swipe to take one off. Stickers already given this week stay. This changes the frame at home, and nothing in Reminders.")
                }
                .lookRows()

                let back = chart.known.filter { known in !lines.contains { $0.text == known } }
                if !back.isEmpty, lines.count < HomeChartChange.mostChores {
                    Section {
                        ForEach(back, id: \.self) { chore in
                            Button(chore) { lines.append(Line(text: chore)) }.accessibilityHint("Adds it to the list above")
                        }
                    } header: {
                        SectionHeader("Had before")
                    }
                    .lookRows()
                }

                if !chart.chores.isEmpty {
                    Section {
                        ForEach(chart.chores, id: \.text) { chore in
                            Toggle(chore.text, isOn: Binding(get: { chore.often }, set: { often in
                                Task { await model.changeCharts(.often(child: chart.id, chore: chore.text, often), said: often ? "It earns one each time." : "It earns one a day.") }
                            }))
                            .disabled(session.busy)
                        }
                    } header: {
                        SectionHeader("A sticker each time")
                    } footer: {
                        FooterText("On, a chore can earn several in a day. Off, it earns one.")
                    }
                    .lookRows()
                }
            }
        }
        .pushedTitle("Chores on the frame")
        .lookPage()
        .task { if session.charts == nil { await model.readCharts() } }
        .onChange(of: chart?.chores.map(\.text), initial: true) { _, now in
            guard let now, now != filledFrom else { return }
            filledFrom = now
            lines = now.map { Line(text: $0) }
        }
    }

    private var wanted: [String] { HomeChartChange.tidied(lines.map(\.text)) }
}

/// What a child is saving for, soonest first.
struct HomePresentsView: View {
    @Environment(AppModel.self) private var model
    let childID: String
    @State private var lines: [Line] = []
    @State private var filledFrom: [HomePresent]?

    private struct Line: Identifiable {
        let id = UUID()
        var present: HomePresent
    }

    var body: some View {
        let session = model.homeExtras
        let chart = session.charts?.chart(childID)
        Form {
            HomeExtrasStatus(isRead: chart != nil) { await model.readCharts() }
            if let chart {
                ForEach($lines) { $line in
                    Section {
                        TextField("Such as a trip to the pool", text: $line.present.name, axis: .vertical).accessibilityLabel("Present")
                        Stepper(value: $line.present.goal, in: HomePresent.fewest...HomePresent.mostStickers) { Text("\(line.present.goal) stickers") }
                        if line.id != lines.first?.id {
                            Button("Save for this one first") {
                                guard let index = lines.firstIndex(where: { $0.id == line.id }) else { return }
                                lines.move(fromOffsets: IndexSet(integer: index), toOffset: 0)
                            }
                        }
                        Button("Remove", role: .destructive) { lines.removeAll { $0.id == line.id } }
                            .accessibilityLabel("Remove \(line.present.name)")
                    } header: {
                        SectionHeader(line.id == lines.first?.id ? "Saving for now" : "After that")
                    }
                    .lookRows()
                }
                Section {
                    if lines.count < HomePresent.most {
                        Button("Add a present", systemImage: "plus") { lines.append(Line(present: HomePresent(name: "", goal: 10))) }
                    }
                    Button("Save these at home") {
                        Task { await model.changeCharts(.presents(child: chart.id, wanted), said: "Your home has the new list.") }
                    }
                    .disabled(session.busy || wanted == plainly(chart.presents))
                } footer: {
                    FooterText("Up to \(HomePresent.most). \(Possessive.of(chart.name)) frame shows the first. They are apart from the rewards in Chore stars. A photo of one is added in Home Assistant.")
                }
                .lookRows()
            }
        }
        .pushedTitle("Presents")
        .lookPage()
        .task { if session.charts == nil { await model.readCharts() } }
        .onChange(of: chart?.presents, initial: true) { _, now in
            guard let now, now != filledFrom else { return }
            filledFrom = now
            // One set at home outside what the stepper takes is brought inside it.
            lines = plainly(now).map { Line(present: $0) }
        }
    }

    private var wanted: [HomePresent] { HomeChartChange.tidied(lines.map(\.present)) }

    private func plainly(_ presents: [HomePresent]) -> [HomePresent] {
        presents.map { HomePresent(id: $0.id, name: $0.name, goal: min(max($0.goal, HomePresent.fewest), HomePresent.mostStickers)) }
    }
}

/// The family's own stickers: those the home has, and those drawn on this phone that can be sent to it.
struct HomeOwnStickersView: View {
    @Environment(AppModel.self) private var model
    @State private var looking: DrawnSticker?
    @State private var removing: HomeOwnSticker?

    var body: some View {
        let session = model.homeExtras
        Form {
            HomeExtrasStatus(isRead: session.charts != nil) { await model.readCharts() }
            if let charts = session.charts {
                Section {
                    if charts.own.isEmpty { Text("None sent yet.").foregroundStyle(Brand.inkMuted) }
                    ForEach(charts.own) { sticker in
                        HStack(spacing: 12) {
                            HomeStickerPicture(name: sticker.id).frame(width: 52, height: 52)
                            Text(sticker.name).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Button("Remove", role: .destructive) { removing = sticker }
                                .buttonStyle(.borderless)
                                .disabled(session.busy)
                                .accessibilityLabel("Remove \(sticker.name)")
                        }
                    }
                } header: {
                    SectionHeader("At home")
                } footer: {
                    FooterText("Every child's frame can use these. Your home keeps them until the last adult's phone is unlinked.")
                }
                .lookRows()

                let ready = model.vault.stickers.drawn.filter { drawn in !charts.own.contains { $0.id == HomeOwnSticker.id(for: drawn.id) } }
                Section {
                    if ready.isEmpty {
                        Text(model.vault.stickers.drawn.isEmpty ? "None drawn yet. Add them in Family, To do, Chore stars, New stickers." : "Your home has all of them.")
                            .foregroundStyle(Brand.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(ready) { sticker in
                        Button { looking = sticker } label: {
                            HStack(spacing: 12) {
                                StickerDrawingView(drawing: sticker.drawing).frame(width: 52, height: 52)
                                Text(sticker.words).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .accessibilityLabel("Look at \(sticker.words)")
                    }
                } header: {
                    SectionHeader("Drawn for you, on this phone")
                } footer: {
                    FooterText("Look at one before it goes. Only its picture and its name are sent, to your home and nowhere else.")
                }
                .lookRows()
            }
        }
        .pushedTitle("The family's own stickers")
        .lookPage()
        .task { if session.charts == nil { await model.readCharts() } }
        .sheet(item: $looking) { HomeStickerApproval(sticker: $0).talksInFront() }
        .confirmationDialog("Remove this sticker from home?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { sticker in
            Button("Remove", role: .destructive) { Task { await model.changeCharts(.forgetSticker(sticker.id), said: "Removed.") } }
        } message: { _ in
            Text("Anywhere it was used shows a star. One drawn on this phone stays here.")
        }
    }
}

/// The drawing, large, and a grown-up's yes to it. Nothing is sent without that tap.
private struct HomeStickerApproval: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let sticker: DrawnSticker
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    StickerDrawingView(drawing: sticker.drawing)
                        .frame(maxWidth: 260)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .accessibilityElement(children: .ignore)
                        .accessibilityAddTraits(.isImage)
                        .accessibilityLabel("The drawing of \(sticker.words)")
                    Text(sticker.words).fixedSize(horizontal: false, vertical: true)
                    if let problem { NoticeRow(problem, kind: .problem) }
                    Button("It's fine, send it home") { send() }
                        .disabled(model.homeExtras.busy)
                        .accessibilityIdentifier("home-sticker-yes")
                } footer: {
                    FooterText("For a grown-up to look at. Your home cuts it out with a white edge, like the rest, and children can pick it from then on.")
                }
                .lookRows()
            }
            .navigationTitle("Look at it first")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Not this one") { dismiss() } } }
            .lookPage()
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 480)
        #endif
    }

    private func send() {
        guard let png = StickerPNG.of(sticker.drawing) else {
            problem = "The picture couldn't be made, so nothing was sent."
            return
        }
        do {
            // The tap on this button is the yes, for this drawing.
            let ready = try HomeStickerToSend(sticker, png: png, approved: true)
            dismiss()
            Task { await model.changeCharts(.sticker(ready), said: "Sent. It can go on a frame now.") }
        } catch {
            problem = (error as? HomeRefusal)?.message ?? "The picture couldn't be made, so nothing was sent."
        }
    }
}

/// One child's screens, for a test or a shot to open.
struct FirstHomeChartScreen: View {
    enum Part { case chart, chores, presents }

    @Environment(AppModel.self) private var model
    let part: Part

    var body: some View {
        Group {
            if let child = model.homeExtras.charts?.children.first {
                switch part {
                case .chart: HomeChartView(childID: child.id)
                case .chores: HomeChoresView(childID: child.id)
                case .presents: HomePresentsView(childID: child.id)
                }
            } else {
                Form { HomeExtrasStatus(isRead: false) { await model.readCharts() } }.lookPage()
            }
        }
        .task { await model.readCharts() }
    }
}
