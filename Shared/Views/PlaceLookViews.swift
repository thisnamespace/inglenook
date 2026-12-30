import InglenookCore
import SwiftUI

/// On one place's own page: what stands for it, a symbol and colour to choose, and, for a place that isn't on the fixed
/// list, one look-up by its name. Behind the money lock, since what is kept names the place.
struct PlaceLookSection: View {
    @Environment(AppModel.self) private var model
    /// The name shown, and the words a statement has for it.
    let name: String
    let payee: String
    let category: MoneyCategory
    /// Everything paid, so a place paid by bank transfer, which may be a person, is never offered.
    let payments: [Payment]
    @State private var found: Data?
    @State private var asking = false
    @State private var problem: String?

    private var key: String { PaymentKey.payee(payee) }

    var body: some View {
        let look = model.placeLooks?.byPlace[key]
        let mayAsk = model.vault.companyLogosOn && model.companyLogosHaveKey && look?.logo == nil
            && CompanyLogos.mayLookUp(payee, payments: payments, shield: model.vault.appShield(now: Date()))
        if !key.isEmpty, model.moneyOpen != nil {
            Section {
                Marked(PlaceFace(payee: payee, category: category)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name)
                        // What the statement calls it, where that isn't the name.
                        if name != PlaceName.shown(payee) { Text(PlaceName.shown(payee)).font(.footnote).foregroundStyle(Brand.inkMuted) }
                    }
                    .accessibilityElement(children: .combine)
                }
                NavigationLink { PlaceLookPicker(name: name, place: key, category: category) } label: { Text("Choose a picture") }
                    .accessibilityIdentifier("place-look-choose")
                if let found { check(found) } else if mayAsk {
                    Button(asking ? "Looking" : "Look up its logo", systemImage: "magnifyingglass") { Task { await lookUp() } }
                        .disabled(asking)
                        .accessibilityHint("Tells Logo.dev this one name")
                        .accessibilityIdentifier("place-look-up")
                }
                if look != nil {
                    Button("Put it back as it was", systemImage: "arrow.uturn.backward") { keep(nil) }
                        .accessibilityIdentifier("place-look-reset")
                }
                if let problem { NoticeRow(problem, kind: .problem) }
            } header: {
                SectionHeader("How it looks")
            } footer: {
                if mayAsk, found == nil {
                    FooterText("Look up its logo sends the name \u{201C}\(key)\u{201D} to Logo.dev, so Logo.dev learns that somebody with your key asked about it. Nothing else goes: no amount, day or card.")
                }
            }
            .lookRows()
        }
    }

    @ViewBuilder private func check(_ logo: Data) -> some View {
        if let image = model.companyLogoShelf.image(from: logo) {
            HStack(spacing: 12) {
                LogoSquare(image: image, side: 44).accessibilityHidden(true)
                Text("Is this the one?").frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            Button("Use it", systemImage: "checkmark") { keep(PlaceLook(logo: logo)) }
                .accessibilityIdentifier("place-look-use")
            Button("No, leave it out", systemImage: "xmark") { found = nil }
        }
    }

    private func lookUp() async {
        asking = true
        problem = nil
        switch await model.lookUpLogo(named: key) {
        case .found(let logo): found = logo
        case .problem(let words): problem = words
        }
        asking = false
    }

    private func keep(_ look: PlaceLook?) {
        do {
            try model.setPlaceLook(look, for: key)
            found = nil
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// A symbol and a colour for one place.
struct PlaceLookPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let name: String
    let place: String
    let category: MoneyCategory
    @State private var symbol: String?
    @State private var colour: TileColour?
    @State private var problem: String?
    @ScaledMetric(relativeTo: .body) private var spot: CGFloat = 44

    private var kept: PlaceLook? { model.placeLooks?.byPlace[place] }
    private var chosenSymbol: String { symbol ?? kept?.symbol ?? category.symbol }
    private var chosenColour: TileColour { colour ?? kept?.colour ?? category.tileColour }

    var body: some View {
        let tile = PlaceTile(symbol: chosenSymbol, colour: chosenColour)
        List {
            Section {
                HStack(spacing: 12) {
                    TileSquare(tile: tile, side: 44).accessibilityHidden(true)
                    Text(name).frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
                Button("Use this", systemImage: "checkmark", action: save)
                    .accessibilityIdentifier("place-look-save")
                if let problem { NoticeRow(problem, kind: .problem) }
            } footer: {
                FooterText("Kept behind the money lock on this device, and shown for every payment here.")
            }
            .lookRows()
            Section {
                grid {
                    ForEach(PlaceLooks.symbols) { one in
                        choice(PlaceTile(symbol: one.name, colour: chosenColour), label: one.label, isChosen: one.name == chosenSymbol) { symbol = one.name }
                    }
                }
            } header: {
                SectionHeader("Symbol")
            }
            .lookRows()
            Section {
                grid {
                    ForEach(TileColour.allCases) { one in
                        choice(PlaceTile(symbol: chosenSymbol, colour: one), label: one.label, isChosen: one == chosenColour) { colour = one }
                    }
                }
            } header: {
                SectionHeader("Colour")
            }
            .lookRows()
        }
        .pushedTitle("Choose a picture")
        .lookPage()
    }

    private func grid<Choices: View>(@ViewBuilder _ choices: () -> Choices) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: min(spot, 64) + 8), spacing: 8)], spacing: 8, content: choices)
            .padding(.vertical, 4)
    }

    /// The chosen one has a ring and a tick, so it is told by more than its colour.
    private func choice(_ tile: PlaceTile, label: String, isChosen: Bool, choose: @escaping () -> Void) -> some View {
        let side = min(spot, 64)
        return Button(action: choose) {
            TileSquare(tile: tile, side: side)
                .overlay(alignment: .bottomTrailing) {
                    if isChosen {
                        Image(systemName: "checkmark.circle.fill")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(Color.black, Color.white)
                            .font(.system(size: side * 0.4))
                    }
                }
                .padding(4)
                .overlay { if isChosen { RoundedRectangle(cornerRadius: side * 0.3).strokeBorder(Color.primary, lineWidth: 2) } }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func save() {
        do {
            try model.setPlaceLook(PlaceLook(symbol: chosenSymbol, colour: chosenColour), for: place)
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}
