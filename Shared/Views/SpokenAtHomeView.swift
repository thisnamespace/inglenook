import InglenookCore
import SwiftUI

// What was asked aloud at home and answered, for an adult to look back on (Michael's decision, 26 Dec 2026). Words only, by
// room and time, on this device and in the vault. Off until it is switched on. No AI is told a word of it, and nothing is
// learned from it.

/// Its own part of Past conversations. Only once a home is linked, on an adult's own phone.
struct SpokenAtHomeLink: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if HomeLink.isShown, model.vault.isAnAdultsPhone, let spoken = model.vault.homeLink?.spoken {
            Section {
                NavigationLink { SpokenAtHomeView() } label: {
                    ValueRow("Spoken at home", value: spoken.isOn ? "\(spoken.lines.count)" : "Off")
                }
            } footer: {
                FooterText("What was asked aloud at home, apart from your conversations here.")
            }
            .lookRows()
        }
    }
}

struct SpokenAtHomeView: View {
    @Environment(AppModel.self) private var model
    /// Nil for every room.
    @State private var room: String?
    @State private var clearing = false
    @State private var shorter: SpokenKeep?

    var body: some View {
        let spoken = model.vault.homeLink?.spoken ?? SpokenAtHome()
        let session = model.homeExtras
        let shown = room.flatMap { spoken.rooms.contains($0) ? $0 : nil }
        let days = spoken.days(in: shown, now: Date(), calendar: .current)
        List {
            Section {
                if model.vault.homeLink == nil {
                    NoticeRow("This phone isn't linked to a home.")
                } else if !model.vault.isAnAdultsPhone {
                    NoticeRow("This is only for an adult's own phone. Say which one is you.")
                    WhoYouAreRows(adultsOnly: true)
                } else {
                    Toggle("Keep what's asked aloud at home", isOn: Binding(get: { spoken.isOn }, set: { on in Task { await model.setSpokenAtHome(on) } }))
                    if spoken.isOn {
                        Picker("Keep for", selection: Binding(get: { spoken.keep }, set: { choose($0, spoken) })) {
                            ForEach(SpokenKeep.allCases) { Text($0.label).tag($0) }
                        }
                        Button(session.collecting ? "Asking your home" : "Look now") { Task { await model.collectSpoken(asked: true) } }
                            .disabled(session.collecting)
                    }
                    if let problem = session.spokenProblem { NoticeRow(problem, kind: .warning) }
                    if spoken.isOn, !model.vault.homeLinkOn { NoticeRow("Your home is paused, so nothing new comes. Switch it on in Settings, Home Assistant.") }
                }
            } footer: {
                FooterText("Each adult's phone keeps its own copy. Your home sends only everyday questions, from rooms someone who looks after it picked and never a child's, and saying \u{201C}forget that\u{201D} there takes the last one off here too. Only words are kept, on this phone and nowhere else. No AI sees them. Switching this off deletes them, and so does unlinking.")
            }
            .lookRows()

            if spoken.isOn {
                if spoken.rooms.count > 1 {
                    Section {
                        Picker("Room", selection: Binding(get: { shown }, set: { room = $0 })) {
                            Text("Every room").tag(String?.none)
                            ForEach(spoken.rooms, id: \.self) { Text($0).tag(String?.some($0)) }
                        }
                    }
                    .lookRows()
                }
                if days.isEmpty {
                    Section {
                        EmptyState(title: "Nothing yet", systemImage: "waveform", message: "What's asked aloud in the rooms picked at home shows here, with its answer.")
                    }
                    .lookRows()
                }
                ForEach(days) { day in
                    Section {
                        ForEach(day.lines) { line in row(line) }
                            .onDelete { offsets in offsets.map { day.lines[$0].id }.forEach(delete) }
                    } header: {
                        SectionHeader(day.day.formatted(date: .complete, time: .omitted))
                    }
                    .lookRows()
                }
                if !spoken.lines.isEmpty {
                    Section { Button("Clear all of it", role: .destructive) { clearing = true } }
                        .lookRows()
                }
            }
        }
        .lookPage()
        .pushedTitle("Spoken at home")
        .refreshable { await model.collectSpoken(asked: true) }
        .alert("Clear what was asked aloud?", isPresented: $clearing) {
            Button("Cancel", role: .cancel) {}
            Button("Clear", role: .destructive) { model.update { $0.homeLink?.spoken.clear() } }
        } message: {
            Text("It goes from this phone now. Another adult's phone keeps its own copy.")
        }
        .confirmationDialog(shorter.map { "Keep for \($0.label)?" } ?? "", isPresented: Binding(get: { shorter != nil }, set: { if !$0 { shorter = nil } }),
                            titleVisibility: .visible, presenting: shorter) { keep in
            Button("Delete the older ones", role: .destructive) { model.update { $0.homeLink?.spoken.setKeep(keep, now: Date()) } }
        } message: { keep in
            let count = spoken.wouldGo(keeping: keep, now: Date())
            Text("\(count) older \(count == 1 ? "one goes" : "ones go") now.")
        }
    }

    private func row(_ line: SpokenAtHome.Line) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(line.question).font(.headline)
            Text(line.answer)
            Text("\(line.room), \(line.at.formatted(date: .omitted, time: .shortened))").font(.footnote).foregroundStyle(Brand.inkMuted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .contextMenu { Button("Delete", systemImage: "trash", role: .destructive) { delete(line.id) } }
    }

    private func delete(_ id: SpokenAtHome.Line.ID) { model.update { $0.homeLink?.spoken.delete(id) } }

    /// A shorter time that would delete some asks first.
    private func choose(_ keep: SpokenKeep, _ spoken: SpokenAtHome) {
        if spoken.wouldGo(keeping: keep, now: Date()) > 0 {
            shorter = keep
        } else {
            model.update { $0.homeLink?.spoken.setKeep(keep, now: Date()) }
        }
    }
}
