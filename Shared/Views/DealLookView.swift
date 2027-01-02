import InglenookCore
import SwiftUI

/// Looks for a better deal on one bill: the words that would go, to change first, then what came back set
/// against what is paid. The comparing is done here (`DealSearch.against`), so the search is never told a price.
struct DealLookView: View {
    @Environment(AppModel.self) private var model
    let item: DueItem
    @State private var words: String
    @State private var looking = false
    @State private var look: AppModel.DealLook?
    @State private var watch = AwayWatch()

    init(item: DueItem) {
        self.item = item
        _words = State(initialValue: DealSearch.words(for: item))
    }

    var body: some View {
        List {
            Section {
                TextField("Such as home broadband deals", text: $words, axis: .vertical)
                    .lineLimit(1...4)
                    .accessibilityLabel("What to look for")
                    .accessibilityIdentifier("deal-words")
                    .disabled(looking)
                if model.webSearchProblem != nil, !looking {
                    NoticeRow(model.webSearchProblem ?? "", kind: .warning, showsWay: WayThere.named(in: model.webSearchProblem ?? "") != .source(.webSearch))
                    SourceSettingsLink(id: .webSearch) { Text("Open Web search") }
                } else {
                    Button(model.dealSearcher.map { "Look with \($0)" } ?? "Look", systemImage: "magnifyingglass") { Task { await start() } }
                        .disabled(looking || words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("deal-look")
                }
                if looking { ProgressView("Looking") }
            } header: {
                SectionHeader("What to look for")
            } footer: {
                FooterText("Only these words go. Never what you pay, who you're with or anything from a statement.")
            }
            .lookRows()
            switch look {
            case .found(let sent, let results): DealResults(results: results, sent: sent, paying: item.extras.price)
            case .stopped(let why): Section { NoticeRow(why, kind: .problem) }.lookRows()
            case nil: EmptyView()
            }
        }
        .waitsWith(watch)
        .pushedTitle("A better deal")
        .lookPage()
        .coversMoney()
    }

    private func start() async {
        looking = true
        look = nil
        look = await model.lookForDeal(words, for: watch)
        looking = false
    }
}

/// What came back, each page opened only by a tap, set against what is paid where that is known.
private struct DealResults: View {
    let results: [WebResult]
    let sent: String
    var paying: Price?

    var body: some View {
        Section {
            if let paying { ValueRow("You pay", value: paying.text) }
            if results.isEmpty { Text("Nothing came back with a page to show.") }
            ForEach(results) { result in
                if let url = URL(string: result.url) {
                    Link(destination: url) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(result.shop)
                            Text(result.what).foregroundStyle(Brand.inkMuted)
                            Text(result.price ?? "No price shown").foregroundStyle(Brand.inkMuted)
                            if let against = DealSearch.against(result.price, paying: paying) {
                                Text(against).font(.footnote).foregroundStyle(Color.primary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .accessibilityHint("Opens the page in your browser")
                }
            }
        } header: {
            SectionHeader("Found on the web")
        } footer: {
            FooterText("Sent: \"\(sent)\". " + DealSearch.caution)
        }
        .lookRows()
    }
}

/// What a search found while the person was away. What they pay isn't kept with it, so nothing is set against it here.
struct AwayDealView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let results: [WebResult]
    let sent: String
    let resultID: AwayResult.ID

    var body: some View {
        NavigationStack {
            List {
                DealResults(results: results, sent: sent)
                Section {
                    DangerButton("Delete these") {
                        model.putAwayResult(resultID)
                        dismiss()
                    }
                } footer: {
                    FooterText("They go by themselves after three days.")
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle("A better deal")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(.close)
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 480)
        #endif
    }
}
