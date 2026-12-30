import InglenookCore
import SwiftUI
#if os(iOS)
import VisionKit
#endif

// Meals and groceries, step 9 (docs/plans/meals.md, section 6): Settings, Meals, Food labels. A
// barcode is scanned with the camera, read on the device, or typed; only its digits go to Open
// Food Facts, and only with Food labels on. Each label is listed here to change or delete.

/// Look a barcode up, and the labels kept so far.
struct FoodLabelsView: View {
    @Environment(AppModel.self) private var model
    /// The ingredient or shopping item a lookup is for, when opened from one.
    var standsFor = ""
    /// Digits already read, such as from a food photo, to look up with a tap.
    var digits = ""
    @State private var barcode = ""
    @State private var note: String?
    /// True when the last lookup found a product, so its note reads as done and not as a warning.
    @State private var found = false
    @State private var looking = false
    @State private var scanning = false

    var body: some View {
        let labels = model.meals.labels
        Form {
            Section {
                Toggle("Look barcodes up at Open Food Facts", isOn: Binding(
                    get: { model.foodLabelsOn },
                    set: { on in Task { await model.setGrant(Grant(access: on ? .read : .off), for: .foodLabels) } }))
                // The host is a row: a footer may hyphenate it (Michael's answer 97, 27 Dec 2026).
                ForEach(ConnectorManifest.manifest(for: .foodLabels).hosts, id: \.self) { AddressRow("Lookups go to", address: $0) }
            } footer: {
                FooterText("Off until you switch it on. A lookup sends the barcode's digits to Open Food Facts, at the address above, and nothing else. Each one is in the Sent log, and a product is asked for once.")
            }
            .lookRows()

            Section {
                if !standsFor.isEmpty {
                    NoticeRow("Looking up a product for \(standsFor)")
                }
                TextField("Barcode digits", text: $barcode)
                    .accessibilityLabel("Barcode digits")
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    .numberPadDone()
                    #endif
                    .onSubmit { lookUp(barcode) }
                Button(looking ? "Looking up" : "Look up") { lookUp(barcode) }
                    .disabled(looking || barcode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                #if os(iOS)
                if BarcodeScanner.canScan {
                    Button("Scan a barcode") { scanning = true }
                        .disabled(looking)
                }
                #endif
                if let note {
                    NoticeRow(note, kind: found ? .done : .warning)
                }
            } header: {
                SectionHeader("A product")
            } footer: {
                FooterText("The camera reads the barcode on this device. No picture is kept or sent.")
            }
            .lookRows()

            if !labels.isEmpty {
                Section {
                    ForEach(labels) { label in
                        NavigationLink {
                            FoodLabelView(barcode: label.barcode)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(label.title)
                                if !label.standsFor.isEmpty {
                                    Text("Used for \(label.standsFor)")
                                        .font(.footnote)
                                        .foregroundStyle(Brand.inkMuted)
                                }
                            }
                        }
                    }
                    .onDelete { offsets in
                        let gone = offsets.compactMap { labels.indices.contains($0) ? labels[$0].barcode : nil }
                        model.setMeals { book in gone.forEach { book.forgetLabel($0) } }
                    }
                } header: {
                    SectionHeader("Labels kept")
                } footer: {
                    FooterText("A label used for an ingredient has its allergens checked and its figures counted, in place of a guess from the name. Swipe to delete one.")
                }
                .lookRows()
            }

            Section {
                FooterText(FoodLabels.credit)
            }
            .lookRows()
        }
        .lookPage()
        .navigationTitle("Food labels")
        .onAppear { if barcode.isEmpty { barcode = digits } }
        #if os(iOS)
        .sheet(isPresented: $scanning) {
            NavigationStack {
                BarcodeScanner { digits in
                    scanning = false
                    barcode = digits
                    lookUp(digits)
                }
                .ignoresSafeArea(edges: .bottom)
                .safeAreaInset(edge: .bottom) {
                    // Read on this device: no picture is kept or sent.
                    Text("Hold the barcode in view. It is read on this device.")
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .padding()
                        .frame(maxWidth: .infinity)
                        .background(.regularMaterial)
                }
                .navigationTitle("Scan a barcode")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { scanning = false }
                    }
                }
            }
        }
        #endif
    }

    private func lookUp(_ digits: String) {
        guard !looking else { return }
        looking = true
        Task {
            let result = await model.lookUpLabel(digits, standsFor: standsFor)
            note = result.note
            found = result.label != nil
            if found { barcode = "" }
            looking = false
        }
    }
}

/// One label: what the packet says, and which ingredient or item it is.
struct FoodLabelView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let barcode: String
    @State private var standsFor = ""
    @State private var loaded = false

    var body: some View {
        Form {
            if let label = model.meals.label(barcode: barcode) {
                Section {
                    Text(label.title)
                    ValueRow("Barcode", value: label.barcode)
                    ValueRow("Looked up", value: PriceCheck.dayText(label.seenAt))
                }
                .lookRows()
                Section {
                    let figures = Self.figures(label.figures)
                    if figures.isEmpty {
                        Text("No figures given")
                            .foregroundStyle(Brand.inkMuted)
                    }
                    ForEach(figures, id: \.name) { figure in
                        ValueRow(figure.name, value: figure.amount)
                    }
                } header: {
                    SectionHeader("In 100 g or 100 ml")
                }
                .lookRows()
                Section {
                    // The warning mark when the packet names any, and always the words.
                    NoticeRow(label.allergenLine, kind: label.allergens.isEmpty && label.traces.isEmpty ? .note : .warning)
                } header: {
                    SectionHeader("Allergens")
                } footer: {
                    FooterText(MealCheck.caution)
                }
                .lookRows()
                Section {
                    TextField("Ingredient or item, such as baked beans", text: $standsFor)
                        .accessibilityLabel("The ingredient or item this product is")
                        .onSubmit { save(label) }
                } header: {
                    SectionHeader("Used for")
                } footer: {
                    TipText("Recipes and the shopping list that name this ingredient then use this label.")
                }
                .lookRows()
                Section {
                    Button("Delete this label", role: .destructive) {
                        loaded = false
                        model.setMeals { $0.forgetLabel(barcode) }
                        dismiss()
                    }
                }
                .lookRows()
            } else {
                Section {
                    NoticeRow("This label has been deleted")
                }
                .lookRows()
            }
        }
        .navigationTitle("Label")
        .onAppear {
            guard !loaded else { return }
            loaded = true
            standsFor = model.meals.label(barcode: barcode)?.standsFor ?? ""
        }
        .onDisappear {
            if loaded, let label = model.meals.label(barcode: barcode) { save(label) }
        }
        .lookPage()
    }

    /// Each figure the packet gave, in the order a label prints them.
    private static func figures(_ figures: LabelFigures) -> [(name: String, amount: String)] {
        let parts: [(TrackPick, Double?)] = [(.calories, figures.kcal), (.protein, figures.protein),
                                             (.carbohydrate, figures.carbohydrate), (.sugars, figures.sugars),
                                             (.fat, figures.fat), (.saturates, figures.saturates),
                                             (.fibre, figures.fibre), (.salt, figures.salt)]
        return parts.compactMap { pick, amount in amount.map { (pick.label, pick.text($0)) } }
    }

    private func save(_ label: FoodLabel) {
        var next = label
        next.standsFor = standsFor
        guard next != label else { return }
        model.keep(next)
    }
}

#if os(iOS)
/// The camera, reading one barcode on the device and handing back its digits.
struct BarcodeScanner: UIViewControllerRepresentable {
    /// A product's barcode, or the square code a home shows to link a phone.
    enum Reads {
        case products, homeCode

        @MainActor var types: Set<DataScannerViewController.RecognizedDataType> {
            switch self {
            case .products: [.barcode(symbologies: [.ean13, .ean8, .upce])]
            case .homeCode: [.barcode(symbologies: [.qr])]
            }
        }
    }

    var reads = Reads.products
    let found: (String) -> Void

    @MainActor static var canScan: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    func makeCoordinator() -> Coordinator { Coordinator(reads: reads, found: found) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: reads.types,
                                                qualityLevel: .balanced, recognizesMultipleItems: false,
                                                isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let reads: Reads
        let found: (String) -> Void
        private var done = false

        init(reads: Reads, found: @escaping (String) -> Void) {
            self.reads = reads
            self.found = found
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in addedItems {
                guard case .barcode(let code) = item, let text = code.payloadStringValue,
                      let read = reads == .products ? Barcode.clean(text) : text else { continue }
                done = true
                dataScanner.stopScanning()
                found(read)
                return
            }
        }
    }
}
#endif
