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
                    NoticeRow(model.webSearchProblem ?? "", kind: .warning)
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
                FooterText("Only these words go. Never what you pay, who you're with or anything from a statement: Inglenook sets the prices side by side itself.")
            }
            .lookRows()
            switch look {
            case .found(let sent, let results): found(results, sent: sent)
            case .stopped(let why): Section { NoticeRow(why, kind: .problem) }.lookRows()
            case nil: EmptyView()
            }
        }
        .pushedTitle("A better deal")
        .lookPage()
        .coversMoney()
    }

    private func found(_ results: [WebResult], sent: String) -> some View {
        Section {
            if let price = item.extras.price { ValueRow("You pay", value: price.text) }
            if results.isEmpty { Text("Nothing came back with a page to show.") }
            ForEach(results) { result in
                if let url = URL(string: result.url) {
                    Link(destination: url) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(result.shop)
                            Text(result.what).foregroundStyle(Brand.inkMuted)
                            Text(result.price ?? "No price shown").foregroundStyle(Brand.inkMuted)
                            if let against = DealSearch.against(result.price, paying: item.extras.price) {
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

    private func start() async {
        looking = true
        look = nil
        look = await model.lookForDeal(words)
        looking = false
    }
}
