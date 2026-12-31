import InglenookCore
import SwiftUI

/// What a company said a key has, asked for on a tap on See every model or Try again, and never by itself.
@MainActor
@Observable
final class ModelListing {
    enum Stage: Equatable {
        case asking
        case listed([String])
        case failed(String)
    }

    private(set) var stage = Stage.asking
    /// The latest tap, so an answer to an earlier one, perhaps about another company, isn't shown for it.
    private var latest = 0

    /// The same request as Check key: the key and nothing else, through the network guard, with its line in the Sent log.
    func ask(_ kind: BrainKind, model: AppModel) {
        stage = .asking
        latest += 1
        let mine = latest
        let settings = model.vault.brain.kind == kind ? model.vault.brain : BrainSettings(kind: kind)
        Task {
            // The key questions go with, which may be the family's.
            let result = await model.checkBrain(settings, typedKey: model.vault.brainKey(for: kind) ?? "")
            guard mine == latest else { return }
            let worked = result.message == BrainKeyCheck.worked(kind, models: result.models.count)
            stage = worked ? .listed(result.models) : .failed(result.message)
        }
    }
}

/// See every model: the ones that can answer, the newest first, with what each costs where that is known.
struct EveryModelView: View {
    @Environment(AppModel.self) private var model
    let kind: BrainKind
    let list: ModelListing
    let chosen: BrainChoice
    let pick: (BrainChoice) -> Void

    var body: some View {
        let company = FamilyKeyWords.company(kind)
        Form {
            switch list.stage {
            case .asking:
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Asking \(company) which models your key has")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
                .lookRows()
            case .failed(let why):
                Section {
                    NoticeRow(why, kind: .problem)
                    Button("Try again") { list.ask(kind, model: model) }
                } footer: {
                    FooterText("The models you had before are still in the menu.")
                }
                .lookRows()
            case .listed(let models):
                let names = BrainRouting.names(models, of: kind)
                Section {
                    if models.isEmpty { Text("\(company) listed no model that can answer questions.") }
                    ForEach(models, id: \.self) { row($0, name: names[$0] ?? $0) }
                } footer: {
                    FooterText(footer(company))
                }
                .lookRows()
            }
        }
        .pushedTitle("Every model")
        .lookPage()
    }

    private func footer(_ company: String) -> String {
        let prices = model.vault.costAsker == .child ? "" : " Prices are in US dollars, as they were on \(ModelPrices.checked)."
        return "What \(company) says your key has. Models for pictures, speech and the like are left out. Asking sent the key and nothing else, and is in the Sent log." + prices
    }

    private func row(_ id: String, name: String) -> some View {
        let choice = BrainChoice(kind: kind, model: id), isChosen = choice == chosen
        let size = ModelSizes.size(of: id, kind)
        return Button { pick(choice) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).foregroundStyle(Color.primary)
                    if let size { Text(SizeWords.goodFor(size).capitalisedFirst).font(.footnote).foregroundStyle(Brand.inkMuted) }
                    if model.vault.costAsker != .child {
                        Text(SizeWords.price(model.vault.costs.price(id, kind: kind, on: CostDay(Date(), calendar: .current))))
                            .font(.footnote)
                            .foregroundStyle(Brand.inkMuted)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if isChosen {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("model-\(id)")
    }
}
