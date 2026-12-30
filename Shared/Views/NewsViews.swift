import InglenookCore
import SwiftUI

// News headlines, and what follows a spoken morning (30 Dec 2026). The BBC is named wherever a headline shows, each is as
// it was written, and each opens its own story. A podcast is a link to Apple's Podcasts app. The rules are `BBCNews`,
// `HeadlineRound` and `MorningExtras` in InglenookCore.

/// Settings, Connections, News headlines.
struct NewsHeadlinesView: View {
    @Environment(AppModel.self) private var model

    private static let facts = [
        "Inglenook asks the BBC for its public list of top stories, only when you ask for the news or hear your morning. The request is the same for everyone and says nothing about you. Each one is in the Sent log.",
        "The headlines are the BBC's own words, in the BBC's order. They are in memory only, and go when Inglenook locks.",
        "A conversation you keep says only how many there were. No AI is shown one, and Inglenook learns nothing from them.",
        "Upsetting ones are found by a plain list of words, so some that are fine are left out and some that aren't are missed. It says how many it left out.",
        "Opening a story goes to the BBC's website or app, which has its own rules on privacy."
    ]

    var body: some View {
        let mornings = model.vault.mornings
        Form {
            Section {
                Toggle("News headlines", isOn: Binding(
                    get: { model.vault.newsOn },
                    set: { on in Task { await model.setGrant(Grant(access: on ? .read : .off), for: .news) } }))
                    .accessibilityIdentifier("news-on")
                ForEach(ConnectorManifest.manifest(for: .news).hosts, id: \.self) { AddressRow("Comes from", address: $0) }
            } footer: {
                FooterText("The BBC's top stories, read out when you ask \u{201C}What's the news?\u{201D} Nothing about you is sent.")
            }
            .lookRows()

            if model.vault.newsOn {
                Section {
                    Picker("How many", selection: Binding(get: { mornings.count }, set: { count in model.update { $0.mornings.setCount(count) } })) {
                        ForEach(MorningExtras.counts, id: \.self) { Text("\($0)").tag($0) }
                    }
                    .tint(Brand.inkMuted)
                    Toggle("After Good morning", isOn: Binding(get: { mornings.inMorning }, set: { on in model.update { $0.mornings.inMorning = on } }))
                    Toggle("Leave out upsetting ones when children are up", isOn: Binding(
                        get: { mornings.gentle }, set: { on in model.update { $0.mornings.gentle = on } }))
                        .accessibilityIdentifier("news-gentle")
                } footer: {
                    FooterText("Children are taken to be up from 05:00 to 21:00. Say \u{201C}stop\u{201D} and it stops. Say \u{201C}tell me more\u{201D} and the story opens.")
                }
                .lookRows()
            }

            Section { HowThisWorksLink("What is asked for, and kept", paragraphs: Self.facts) }
                .lookRows()
        }
        .pushedTitle("News headlines")
        .lookPage()
    }
}

/// Settings, Briefing, Mornings and evenings: what comes after the day.
struct AfterTheMorningSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let mornings = model.vault.mornings
        Section {
            NavigationLink { NewsHeadlinesView() } label: {
                ValueRow("News headlines", value: !model.vault.newsOn ? "Off" : mornings.inMorning ? "\(mornings.count)" : "Only when I ask")
            }
            NavigationLink { ThenPlayView() } label: { ValueRow("Then play", value: mornings.podcasts.first?.name ?? "Nothing") }
                .accessibilityIdentifier("then-play")
        } header: {
            SectionHeader("After it")
        }
        .lookRows()
    }
}

/// The podcasts to offer after the morning, and how to have one play with no hands.
struct ThenPlayView: View {
    @Environment(AppModel.self) private var model
    @State private var typed = ""
    @State private var problem: String?

    var body: some View {
        let podcasts = model.vault.mornings.podcasts
        let offered = Podcast.offered.filter { one in !podcasts.contains { $0.id == one.id } }
        List {
            if !podcasts.isEmpty {
                Section {
                    ForEach(podcasts) { podcast in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(podcast.name)
                            if podcast.id != podcasts.first?.id {
                                Button("Offer first") { model.update { $0.mornings.putFirst(podcast.id) } }
                                    .buttonStyle(.borderless)
                                    .frame(minHeight: 44)
                                    .accessibilityLabel("Offer \(podcast.name) first")
                            }
                        }
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { podcasts[$0].id }
                        model.update { vault in ids.forEach { vault.mornings.remove($0) } }
                    }
                } header: {
                    SectionHeader("After Good morning")
                } footer: {
                    FooterText("The first is offered at the end. Tap it, or say \u{201C}play\u{201D}, and it opens in Apple's Podcasts app, where you press play.")
                }
                .lookRows()
            }

            Section {
                ForEach(offered) { podcast in
                    Button("Add \(podcast.name)") { add(podcast) }
                }
                AddRow("Link from Apple Podcasts", text: $typed, addLabel: "Add podcast", wraps: true) {
                    guard !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                    do {
                        add(try Podcast.read(typed))
                        if problem == nil { typed = "" }
                    } catch {
                        problem = (error as? Podcast.Problem ?? .noLink).message
                    }
                }
                .plainInput()
                if let problem { NoticeRow(problem, kind: .problem) }
            } header: {
                SectionHeader("Add one")
            } footer: {
                FooterText("In Podcasts, open a show, tap the three dots, then Share Show and Copy. Inglenook only keeps the link.")
            }
            .lookRows()

            #if os(iOS)
            Section {
                ForEach(Array(MorningExtras.handsFreeSteps.enumerated()), id: \.offset) { step in
                    Text("\(step.offset + 1). \(step.element)").fixedSize(horizontal: false, vertical: true)
                }
                Button("Open Shortcuts") {
                    problem = nil
                    guard let url = EmailWatch.newShortcut else { return }
                    Task {
                        if await !model.openLink(url) { problem = "Nothing on this device could open Shortcuts." }
                    }
                }
                .accessibilityIdentifier("then-play-shortcuts")
            } header: {
                SectionHeader("With no hands")
            } footer: {
                FooterText("When you stop your alarm, the day is said and then Apple plays the podcast. Your phone may ask for Face ID first.")
            }
            .lookRows()
            #endif
        }
        .pushedTitle("Then play")
        .lookPage()
    }

    private func add(_ podcast: Podcast) {
        var mornings = model.vault.mornings
        do {
            try mornings.add(podcast)
            model.update { $0.mornings = mornings }
            problem = nil
        } catch {
            problem = (error as? Podcast.Problem ?? .noLink).message
        }
    }
}

/// Under a turn in the conversation: the headlines, each opening its story, and the podcasts to play next.
struct NewsTurnRows: View {
    @Environment(AppModel.self) private var model
    let turn: NewsTurn
    @State private var problem: String?

    var body: some View {
        if turn.showsList, let round = turn.round, !round.headlines.isEmpty {
            Text("From the BBC").font(.footnote).foregroundStyle(Brand.inkMuted)
            ForEach(round.headlines) { headline in
                Button { open(headline.link) } label: {
                    // As the BBC wrote it, and all of it.
                    Text(verbatim: headline.title)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .accessibilityHint("Opens the story at the BBC")
                .accessibilityIdentifier("headline-\(round.headlines.firstIndex(of: headline) ?? 0)")
            }
        }
        ForEach(turn.play) { podcast in
            Button("Play \(podcast.name)") {
                if let link = podcast.link { open(link) }
            }
            .accessibilityHint("Opens it in Apple's Podcasts app")
        }
        if let problem { NoticeRow(problem, kind: .problem) }
    }

    private func open(_ link: URL) {
        problem = nil
        AnswerSpeaker.shared.stop()
        Task {
            if await !model.openLink(link) { problem = "Nothing on this device could open that." }
        }
    }
}

/// What Inglenook knows: the choices for the morning (rule 6). Never a headline.
struct MorningExtrasKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let mornings = model.vault.mornings
        if mornings != .none {
            Section {
                NavigationLink { NewsHeadlinesView() } label: { ValueRow("Headlines to hear", value: "\(mornings.count)") }
                ForEach(mornings.podcasts) { podcast in Text(podcast.name) }
                    .onDelete { offsets in
                        let ids = offsets.map { mornings.podcasts[$0].id }
                        model.update { vault in ids.forEach { vault.mornings.remove($0) } }
                    }
                Button("Clear", role: .destructive) { model.update { $0.mornings = .none } }
                    .accessibilityLabel("Clear the headlines and podcasts choices")
            } header: {
                SectionHeader("Headlines and podcasts")
            } footer: {
                FooterText("How many headlines you hear, and the podcasts to play after your morning. Never a headline. No AI sees these.")
            }
            .lookRows()
        }
    }
}
