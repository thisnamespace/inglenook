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
    @State private var barcode = ""
    @State private var note: String?
    @State private var looking = false
    @State private var scanning = false

    var body: some View {
        let labels = model.meals.labels
        Form {
            Section {
                Toggle("Look barcodes up at Open Food Facts", isOn: Binding(
                    get: { model.foodLabelsOn },
                    set: { on in Task { await model.setGrant(Grant(access: on ? .read : .off), for: .foodLabels) } }))
            } footer: {
                FooterText("Off until you switch it on. A lookup sends the barcode's digits to world.openfoodfacts.org and nothing else. Each one is in the Sent log, and a product is asked for once.")
            }

            Section {
                if !standsFor.isEmpty {
                    Text("Looking up a product for \(standsFor)")
                }
                TextField("Barcode digits", text: $barcode)
                    .accessibilityLabel("Barcode digits")
                    #if os(iOS)
                    .keyboardType(.numberPad)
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
                    Text(note)
                }
            } header: {
                Text("A product")
            } footer: {
                FooterText("The camera reads the barcode on this device. No picture is kept or sent.")
            }

            if !labels.isEmpty {
                Section {
                    ForEach(labels) { label in
                        NavigationLink {
                            FoodLabelView(barcode: label.barcode)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(label.title)
                                if !label.standsFor.isEmpty {
                                    Text("Used for \(label.standsFor)")
                                }
                            }
                        }
                    }
                    .onDelete { offsets in
                        let gone = offsets.compactMap { labels.indices.contains($0) ? labels[$0].barcode : nil }
                        model.setMeals { book in gone.forEach { book.forgetLabel($0) } }
                    }
                } header: {
                    Text("Labels kept")
                } footer: {
                    FooterText("A label used for an ingredient has its allergens checked and its figures counted, in place of a guess from the name. Swipe to delete one.")
                }
            }

            Section {
                FooterText(FoodLabels.credit)
            }
        }
        .navigationTitle("Food labels")
        #if os(iOS)
        .sheet(isPresented: $scanning) {
            BarcodeScanner { digits in
                scanning = false
                barcode = digits
                lookUp(digits)
            }
            .ignoresSafeArea()
        }
        #endif
    }

    private func lookUp(_ digits: String) {
        guard !looking else { return }
        looking = true
        Task {
            let result = await model.lookUpLabel(digits, standsFor: standsFor)
            note = result.note
            if result.label != nil { barcode = "" }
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
                Section {
                    Text(label.figures.line.isEmpty ? "No figures given" : label.figures.line)
                } header: {
                    Text("In 100 g or 100 ml")
                }
                Section {
                    Text(label.allergenLine)
                } header: {
                    Text("Allergens")
                } footer: {
                    FooterText(MealCheck.caution)
                }
                Section {
                    TextField("Ingredient or item, such as baked beans", text: $standsFor)
                        .accessibilityLabel("The ingredient or item this product is")
                        .onSubmit { save(label) }
                } header: {
                    Text("Used for")
                } footer: {
                    FooterText("Recipes and the shopping list that name this ingredient then use this label.")
                }
                Section {
                    Button("Delete this label", role: .destructive) {
                        loaded = false
                        model.setMeals { $0.forgetLabel(barcode) }
                        dismiss()
                    }
                }
            } else {
                Section {
                    Text("This label has been deleted")
                }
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
    let found: (String) -> Void

    @MainActor static var canScan: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    func makeCoordinator() -> Coordinator { Coordinator(found: found) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce])],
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
        let found: (String) -> Void
        private var done = false

        init(found: @escaping (String) -> Void) {
            self.found = found
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in addedItems {
                guard case .barcode(let code) = item, let digits = code.payloadStringValue.flatMap(Barcode.clean) else { continue }
                done = true
                dataScanner.stopScanning()
                found(digits)
                return
            }
        }
    }
}
#endif
