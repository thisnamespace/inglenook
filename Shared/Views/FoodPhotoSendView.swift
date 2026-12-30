import InglenookCore
import SwiftUI

/// Before a food photo goes to Claude: the exact picture, who gets it, what is asked and what they keep.
/// Nothing goes until Send. The picture on this screen is opened from the very bytes that would be sent, and it
/// stands in for the consent sheet each time, since it says more (Apple's guideline 5.1.2(i)).
struct FoodPhotoSendView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        PictureSendForm(checked: model.foodPhoto.checked, shown: model.foodPhoto.shown, question: FoodPhotoAsk.question) { model.sendFoodPhoto($0) }
    }
}

/// The same screen for a photo of the fridge, cupboard or freezer (`AppModel+FridgeAsk.swift`).
struct FridgePhotoSendView: View {
    @Environment(AppModel.self) private var model
    let id: FridgePhotoSession.Picture.ID
    let needUsing: Bool

    var body: some View {
        let picture = model.fridgePhoto.picture(id)
        PictureSendForm(checked: picture?.checked, shown: picture?.shown, question: FridgePhotoAsk.question) {
            model.sendFridgePhoto($0, of: id, needUsing: needUsing)
        }
    }
}

/// The picture is handed in from memory each time this is drawn, so once it has gone there is nothing to send.
private struct PictureSendForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    let checked: CheckedPicture?
    let shown: FoodPhotoOnDevice.Drawn?
    let question: String
    let send: (CheckedPicture) -> Void

    var body: some View {
        NavigationStack {
            Form {
                if let checked, let shown {
                    Section {
                        FoodPhotoPicture(drawn: shown, label: "The picture that will be sent")
                    } footer: {
                        FooterText("This picture and nothing else of the photo: not where or when it was taken, or on what. \(checked.picture.width) by \(checked.picture.height) pixels.")
                    }
                    .lookRows()
                    if !checked.words.isEmpty {
                        Section {
                            NoticeRow("These words can be read in it: \(checked.words.joined(separator: ", ")). Crop the picture if you don't want them to go.", kind: .warning)
                        }
                        .lookRows()
                    }
                    Section {
                        ValueRow("To", value: "\(FoodPhotoAsk.company), who make Claude")
                        AddressRow("At", address: FoodPhotoAsk.host)
                        ValueRow("Model", value: model.vault.foodPhotoModel)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("The question with it").font(.footnote).foregroundStyle(Brand.inkMuted)
                            Text(question)
                        }
                        .accessibilityElement(children: .combine)
                    } header: {
                        SectionHeader("Where it goes")
                    } footer: {
                        FooterText("It goes with your own Claude key. The question is the same every time, and nothing about you or your family goes with it. Inglenook has no server and sees none of it.")
                    }
                    .lookRows()
                    Section {
                        ForEach(FoodPhotoAsk.keeps, id: \.self) { Text($0) }
                    } header: {
                        SectionHeader("What \(FoodPhotoAsk.company) keeps")
                    } footer: {
                        FooterText("These are \(FoodPhotoAsk.company)'s terms, not Inglenook's. The send is listed in Settings, Privacy, Sent log, without the picture.")
                    }
                    .lookRows()
                } else {
                    Section { NoticeRow("There's no checked picture to send.") }
                        .lookRows()
                }
            }
            .lookPage()
            .navigationTitle("Send to Claude?")
            #if os(iOS)
            // Inline, between Don't send and Send, the title was cut to "Send to Cla..." at the
            // accessibility sizes on an iPhone (29 Dec 2026), so there it goes under them.
            .navigationBarTitleDisplayMode(textSize.isAccessibilitySize ? .large : .inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Don't send") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") {
                        if let checked { send(checked) }
                        dismiss()
                    }
                    .disabled(checked == nil)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 560)
        #endif
    }
}

/// The picture in a row, whole.
struct FoodPhotoPicture: View {
    let drawn: FoodPhotoOnDevice.Drawn
    let label: String

    var body: some View {
        Image(decorative: drawn.image, scale: 1)
            .resizable()
            .scaledToFit()
            .clipShape(.rect(cornerRadius: 12))
            .frame(maxWidth: 520, maxHeight: 420)
            .frame(maxWidth: .infinity)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isImage)
    }
}

/// Cropping: a corner at a time, by dragging, or with VoiceOver's adjust gesture.
struct FoodPhotoCropView: View {
    @Environment(\.dismiss) private var dismiss
    let whole: FoodPhotoOnDevice.Drawn?
    var hint = "Drag the corners so only the food is left."
    let done: (CropBox) -> Void
    @State private var box = CropBox.whole

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text(hint)
                    .foregroundStyle(Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if let whole {
                    GeometryReader { space in
                        cropper(whole, size: Self.fitted(whole, in: space.size))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .padding(24)
            .background(Brand.page.ignoresSafeArea())
            .navigationTitle("Crop")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Crop") {
                        done(box)
                        dismiss()
                    }
                }
            }
        }
        // A drag down the picture moves a corner, never the sheet.
        .interactiveDismissDisabled()
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 480)
        #endif
    }

    private func cropper(_ whole: FoodPhotoOnDevice.Drawn, size: CGSize) -> some View {
        let kept = CGRect(x: box.left * size.width, y: box.top * size.height,
                          width: (box.right - box.left) * size.width, height: (box.bottom - box.top) * size.height)
        return ZStack(alignment: .topLeading) {
            Image(decorative: whole.image, scale: 1)
                .resizable()
                .frame(width: size.width, height: size.height)
                .accessibilityHidden(true)
            // What goes is left clear; the rest is dimmed.
            Path { path in
                path.addRect(CGRect(origin: .zero, size: size))
                path.addRect(kept)
            }
            .fill(Color.black.opacity(0.6), style: FillStyle(eoFill: true))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            Rectangle()
                .strokeBorder(Color.white, lineWidth: 2)
                .frame(width: kept.width, height: kept.height)
                .offset(x: kept.minX, y: kept.minY)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            ForEach(CropBox.Corner.allCases, id: \.self) { corner in handle(corner, size: size) }
        }
        .frame(width: size.width, height: size.height)
        .coordinateSpace(.named("crop"))
    }

    private func handle(_ corner: CropBox.Corner, size: CGSize) -> some View {
        let at = box.position(of: corner)
        return Circle()
            .fill(Color.white)
            .overlay { Circle().strokeBorder(Color.black, lineWidth: 2) }
            .frame(width: 26, height: 26)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("crop")).onChanged { drag in
                guard size.width > 0, size.height > 0 else { return }
                box.move(corner, x: drag.location.x / size.width, y: drag.location.y / size.height)
            })
            .accessibilityElement()
            .accessibilityLabel(corner.label)
            .accessibilityValue("\(Int((at.x * 100).rounded()))% across, \(Int((at.y * 100).rounded()))% down")
            .accessibilityHint("Swipe down to bring it in, up to let it out")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: box.nudge(corner, inwards: false)
                case .decrement: box.nudge(corner, inwards: true)
                @unknown default: break
                }
            }
            .offset(x: at.x * size.width - 22, y: at.y * size.height - 22)
    }

    /// The whole picture as large as it fits.
    private static func fitted(_ whole: FoodPhotoOnDevice.Drawn, in space: CGSize) -> CGSize {
        let width = CGFloat(whole.image.width), height = CGFloat(whole.image.height)
        guard width > 0, height > 0 else { return .zero }
        let scale = max(0, min(space.width / width, space.height / height))
        return CGSize(width: width * scale, height: height * scale)
    }
}
