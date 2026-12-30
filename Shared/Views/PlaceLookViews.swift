import InglenookCore
import PhotosUI
import SwiftUI

/// On one place's own page: what stands for it, and a symbol and colour or a photo to choose. Behind the money lock,
/// since what is kept names the place.
struct PlaceLookSection: View {
    @Environment(AppModel.self) private var model
    /// The name shown, and the words a statement has for it.
    let name: String
    let payee: String
    let category: MoneyCategory
    @State private var problem: String?

    private var key: String { PaymentKey.payee(payee) }

    var body: some View {
        let look = model.placeLooks?.byPlace[key]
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
                if look != nil {
                    Button("Put it back as it was", systemImage: "arrow.uturn.backward") { keep(nil) }
                        .accessibilityIdentifier("place-look-reset")
                }
                if let problem { NoticeRow(problem, kind: .problem) }
            } header: {
                SectionHeader("How it looks")
            }
            .lookRows()
        }
    }

    private func keep(_ look: PlaceLook?) {
        do {
            try model.setPlaceLook(look, for: key)
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// A symbol and a colour for one place, or a photo of the person's own.
struct PlaceLookPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let name: String
    let place: String
    let category: MoneyCategory
    @State private var symbol: String?
    @State private var colour: TileColour?
    @State private var problem: String?
    @State private var picked: PhotosPickerItem?
    @State private var isWorking = false
    @ScaledMetric(relativeTo: .body) private var spot: CGFloat = 44

    private var kept: PlaceLook? { model.placeLooks?.byPlace[place] }
    private var chosenSymbol: String { symbol ?? kept?.symbol ?? category.symbol }
    private var chosenColour: TileColour { colour ?? kept?.colour ?? category.tileColour }

    var body: some View {
        let tile = PlaceTile(symbol: chosenSymbol, colour: chosenColour)
        List {
            Section {
                HStack(spacing: 12) {
                    // The photo or logo kept, until a symbol or a colour is tapped.
                    if symbol == nil, colour == nil, let picture = kept?.picture, let image = model.companyLogoShelf.image(from: picture) {
                        LogoSquare(image: image, side: 44).accessibilityHidden(true)
                    } else {
                        TileSquare(tile: tile, side: 44).accessibilityHidden(true)
                    }
                    Text(name).frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
                Button("Use this symbol", systemImage: "checkmark", action: save)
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
            photos
        }
        .pushedTitle("Choose a picture")
        .lookPage()
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            Task { await use(item) }
        }
    }

    private var photos: some View {
        Section {
            PlacePhotosToggle()
            if model.placeLooks?.usesPhotos == true {
                // iOS shows the library: Inglenook gets only the photo tapped.
                PhotosPicker(selection: $picked, matching: .images) {
                    Label(isWorking ? "Adding the photo" : kept?.photo == nil ? "Choose a photo" : "Choose another photo", systemImage: "photo.on.rectangle")
                }
                .disabled(isWorking)
                .accessibilityIdentifier("place-look-photo")
                if kept?.photo != nil {
                    Button("Remove the photo", role: .destructive, action: removePhoto)
                        .accessibilityIdentifier("place-look-remove-photo")
                }
            }
        } header: {
            SectionHeader("Your own photo")
        } footer: {
            FooterText("Cut square and drawn again small, without where or when it was taken. Only that small copy is kept, behind the money lock on this device. Switching this off deletes every photo you chose for a place.")
        }
        .lookRows()
    }

    private func use(_ item: PhotosPickerItem) async {
        isWorking = true
        defer { isWorking = false }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw AppModel.PictureProblem.unreadable }
            try await model.setPlacePhoto(data, for: place)
            symbol = nil
            colour = nil
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }

    private func removePhoto() {
        do {
            try model.setPlaceLook(nil, for: place)
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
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

/// The switch for photos of the person's own on places, here and in What Inglenook knows. Off until they switch it on.
struct PlacePhotosToggle: View {
    @Environment(AppModel.self) private var model
    @State private var problem: String?

    var body: some View {
        Toggle("Use your own photos for places", isOn: Binding(
            get: { model.placeLooks?.usesPhotos == true },
            set: { on in
                do {
                    try model.setUsesPlacePhotos(on)
                    problem = nil
                } catch {
                    problem = error.localizedDescription
                }
            }))
            .accessibilityIdentifier("place-photos")
        if let problem { NoticeRow(problem, kind: .problem) }
    }
}
