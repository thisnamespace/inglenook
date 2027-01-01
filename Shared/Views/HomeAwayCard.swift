import InglenookCore
import SwiftUI

// "Done while you were away" on Home (Michael's decision, 30 Dec 2026): a row for each thing that finished or stopped,
// and the review each opens. Nothing is added, changed or sent until the person has looked and tapped (rule 4).

struct HomeAwayCard: View {
    @Environment(AppModel.self) private var model
    let card: HomeCard?

    var body: some View {
        let rows = model.awayRows
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text(HomeAside.away.title)
                    .font(.headline)
                    .foregroundStyle(Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("home-away")
                    .padding(.top, 10)
                    .padding(.bottom, 4)
                ForEach(rows) { result in
                    if result.id != rows.first?.id { Divider() }
                    HomeAwayRow(result: result)
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Surface.card, in: .rect(cornerRadius: 16))
            .homeMenu(card)
        }
    }
}

private struct HomeAwayRow: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door
    @Environment(\.dynamicTypeSize) private var typeSize
    let result: AwayResult

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 4))
        layout {
            if result.hasReview {
                Button { open { await model.openAwayResult(result) } } label: { words }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens it to look at")
                    .accessibilityIdentifier("away-open-\(result.kind.rawValue)")
            } else {
                words
            }
            HStack(spacing: 0) {
                if result.canCarryOn {
                    Button { open { await model.carryOnAway(result) } } label: {
                        Text("Carry on")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Brand.tileInk)
                            .fixedSize(horizontal: true, vertical: false)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Carry on with \(result.name)")
                    .accessibilityIdentifier("away-carry-on-\(result.kind.rawValue)")
                }
                Button { model.putAwayResult(result.id) } label: {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Brand.inkMuted)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Put away \(result.name)")
                .accessibilityHint(result.finding == nil ? "" : "What was found is deleted")
                .accessibilityIdentifier("away-put-away-\(result.kind.rawValue)")
            }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(result.name).fontWeight(.semibold).foregroundStyle(Color.primary)
            Text(result.line).font(.subheadline).foregroundStyle(Brand.inkMuted)
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func open(_ work: @escaping @MainActor () async -> AppModel.AwayReview?) {
        Task {
            guard let review = await work() else { return }
            if case .conversation = review { model.showsAwayAnswer = true } else { door.sheet = .away(review) }
        }
    }
}

/// Where a row on Home is looked at: the screen the thing was started from, with what was found on it.
struct AwayReviewSheet: View {
    @Environment(AppModel.self) private var model
    let review: AppModel.AwayReview

    var body: some View {
        switch review {
        case .collection(let kind, let id): CollectionJobSheet(kind: kind, collectionID: id)
        case .letter(let capture, _): CaptureView(resuming: capture)
        case .recipes(let id): RecipePagesSheet().onDisappear { model.closeAwayRecipes(id) }
        case .statements(let result): AwayStatementsView(result: result)
        case .prices(let result): AwayPricesView(result: result)
        case .book(let kept, let found, _): BookForm(kept: kept, found: found)
        case .craft(let craft, let children, let id): AwayCraftView(craft: craft, childIDs: children, resultID: id)
        case .sticker(let drawing, let words, let id): AwayStickerView(drawing: drawing, words: words, resultID: id)
        case .foods(let id): AwayFoodsView(resultID: id)
        case .plate: AwayPlateView()
        case .dayOut: DaysOutView(showing: model.dayOuts.plan)
        case .deal(let results, let sent, let id): AwayDealView(results: results, sent: sent, resultID: id)
        case .conversation: EmptyView()
        }
    }
}

/// Statements that were read while the person was away. With money locked they open once it is.
private struct AwayStatementsView: View {
    @Environment(AppModel.self) private var model
    let result: AwayResult
    @State private var statements: [Statement]?

    var body: some View {
        Group {
            if let statements {
                StatementView(bills: model.spendingBills, reading: statements)
            } else {
                NavigationStack {
                    List {}
                        .lookPage()
                        .coversMoney()
                        .navigationTitle("Bank statement")
                        #if os(iOS)
                        .navigationBarTitleDisplayMode(.inline)
                        #endif
                        .wayOut(.close)
                }
                #if os(macOS)
                .frame(minWidth: 480, minHeight: 520)
                #endif
            }
        }
        .onChange(of: model.moneyIsLocked, initial: true) {
            if statements == nil { statements = model.awayStatements(result) }
        }
        // Closing a statement drops it, as it always does. One nobody has opened yet stays.
        .onDisappear { if statements != nil, model.state == .unlocked { model.putAwayResult(result.id) } }
    }
}

/// The shop prices a check found, to look at before they are used to choose where to buy.
private struct AwayPricesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let result: AwayResult

    private var found: (prices: [PriceSeen], asked: [PriceQuery]) {
        if case .prices(let prices, let asked)? = result.finding { return (prices, asked) }
        return ([], [])
    }

    var body: some View {
        let prices = found.prices, asked = found.asked
        NavigationStack {
            List {
                Section {
                    ForEach(asked, id: \.itemKey) { item in
                        let theirs = prices.filter { $0.itemKey == item.itemKey }.sorted { $0.pence < $1.pence }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).foregroundStyle(Color.primary)
                            Text(theirs.isEmpty ? "No price found" : theirs.map { "\($0.shop.name) \(PriceSeen.pounds($0.pence))" }.joined(separator: ", "))
                                .font(.subheadline)
                                .foregroundStyle(Brand.inkMuted)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .combine)
                    }
                } footer: {
                    FooterText("Used, they decide which shop each thing is under. Nothing on your list changes until you tap Use.")
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle("Shop prices")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(.close)
            .toolbar {
                // With none found there is nothing to use, and each row says so.
                if !prices.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Use") {
                            model.useAwayPrices(result)
                            dismiss()
                        }
                        .accessibilityLabel("Use these prices")
                        .accessibilityIdentifier("away-use-prices")
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 420)
        #endif
    }
}

/// What Inglenook knows: what waits on Home to be looked at, with Clear (rule 6).
struct AwayKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !model.vault.away.results.isEmpty {
            Section {
                ForEach(Array(model.vault.away.listings.enumerated()), id: \.offset) { _, line in
                    Text(line).fixedSize(horizontal: false, vertical: true)
                }
                DangerButton("Clear") { model.forgetAway() }
                    .accessibilityIdentifier("away-clear")
            } header: {
                SectionHeader("Done while you were away")
            } footer: {
                FooterText("Things you started that finished or stopped after you left. They wait on Home until you have looked, for three days at most, and go if you switch off what they came from. Bank statements are behind the money lock when you have one.")
            }
            .lookRows()
        }
    }
}

/// Says whether a screen is still there for what it started (`AwayWatch`).
private struct WaitsWith: ViewModifier {
    let watch: AwayWatch

    func body(content: Content) -> some View {
        content
            .onAppear { watch.isHere = true }
            .onDisappear { watch.isHere = false }
    }
}

extension View {
    /// Once this has gone, what it started goes on Home instead of into it.
    func waitsWith(_ watch: AwayWatch) -> some View { modifier(WaitsWith(watch: watch)) }
}
