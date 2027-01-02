import InglenookCore
import PhotosUI
import SwiftUI

// A photo of the fridge (Michael, 30 Dec 2026), from What we have in and from "Anything that needs using up?". The
// pictures and the foods live in `FridgePhotoSession`, never in a view, so a lock takes them all.

/// "Take a photo of the fridge", where Apple's model on this device can name foods, or with Fridge photos on. Not there
/// otherwise.
struct FridgePhotoButton: View {
    @Environment(AppModel.self) private var model
    /// From "Anything that needs using up?", where each food starts off as one that does.
    var needUsing = false
    /// What to say once some foods are in.
    let done: (String) -> Void
    @State private var looking = false
    @State private var result: String?
    #if DEBUG
    @State private var opened = false
    #endif

    var body: some View {
        if model.canLookInTheFridge {
            Button("Take a photo of the fridge", systemImage: "camera") { looking = true }
                .accessibilityIdentifier("fridge-photo")
                // Swiped away counts as Cancel: the pictures go.
                .sheet(isPresented: $looking, onDismiss: finish) {
                    FridgePhotoSheet(needUsing: needUsing) { result = $0 }
                        .environment(model)
                        .talksInFront()
                }
                #if DEBUG
                .task {
                    guard FridgePhotoSeed.isOn, !needUsing, !opened, let photo = FoodPhotoSeed.photo else { return }
                    opened = true
                    looking = true
                    model.takeFridgePhotos([photo], needUsing: needUsing)
                }
                #endif
        }
    }

    private func finish() {
        model.fridgePhoto.clear()
        if let result { done(result) }
        result = nil
    }
}

/// The foods named while the person was away, each to confirm as ever. The picture has gone.
struct AwayFoodsView: View {
    @Environment(AppModel.self) private var model
    let resultID: AwayResult.ID

    var body: some View {
        FridgePhotoSheet(needUsing: false) { words in
            model.putAwayResult(resultID)
            _ = ResultDesk.shared.say(words)
        }
        .onDisappear { model.fridgePhoto.clear() }
    }
}

/// The photos, then each food found, to confirm, change or skip.
private struct FridgePhotoSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let needUsing: Bool
    /// Told what to say, when any food was confirmed.
    let done: (String) -> Void
    @State private var chosen: [PhotosPickerItem] = []
    @State private var taking = false
    @State private var sending: FridgePictureRef?
    @State private var cropping: FridgePictureRef?

    var body: some View {
        let session = model.fridgePhoto
        NavigationStack {
            Form {
                pictures
                if model.fridgePhotosOn {
                    ForEach(session.pictures) { picture in
                        FridgeAskSection(picture: picture, number: number(of: picture), needUsing: needUsing, ask: { sending = FridgePictureRef(id: picture.id) },
                                         crop: { cropping = FridgePictureRef(id: picture.id) })
                    }
                }
                if session.isLooking || session.note != nil {
                    Section {
                        if session.isLooking { ProgressView(session.waitingFor) }
                        if let note = session.note { NoticeRow(note) }
                    }
                    .lookRows()
                }
                ForEach(session.finds.finds) { FridgeFindSection(find: $0) }
                if session.finds.waiting > 0 {
                    Section {
                        Text(session.finds.waiting == 1 ? "1 food isn't confirmed yet. It is left out unless you tap It's in."
                             : "\(session.finds.waiting) foods aren't confirmed yet. They are left out unless you tap It's in.")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .lookRows()
                }
            }
            .lookPage()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("What is in")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(.cancel(hasChanges: session.finds.confirmed > 0))
            .saveButton("Done", missing: session.finds.confirmed == 0 ? "Say yes to at least one food first." : nil) {
                if let words = model.finishFridgePhotos() { done(words) }
                dismiss()
            }
        }
        .onChange(of: chosen) { _, picked in
            guard !picked.isEmpty else { return }
            chosen = []
            let turn = session.turn
            Task {
                var photos: [Data] = []
                for item in picked { if let photo = try? await item.loadTransferable(type: Data.self) { photos.append(photo) } }
                // Cancelled or locked while they were read: nothing is looked at.
                guard session.isCurrent(turn) else { return }
                if photos.isEmpty { session.say("Inglenook couldn't read that picture. Try another one.") }
                model.takeFridgePhotos(photos, needUsing: needUsing)
            }
        }
        .sheet(item: $sending) { FridgePhotoSendView(id: $0.id, needUsing: needUsing).environment(model).talksInFront() }
        .sheet(item: $cropping) { ref in
            FoodPhotoCropView(whole: model.fridgePhoto.picture(ref.id)?.drawn) { model.cropFridgePicture(ref.id, to: $0) }
                .environment(model)
                .talksInFront()
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $taking) {
            PhotoTaker { photo in
                taking = false
                if let photo { model.takeFridgePhotos([photo], needUsing: needUsing) }
            }
            .ignoresSafeArea()
        }
        #else
        .frame(minWidth: 460, minHeight: 560)
        #endif
    }

    /// Which of several, to tell their buttons apart. Nil for the only one.
    private func number(of picture: FridgePhotoSession.Picture) -> Int? {
        let pictures = model.fridgePhoto.pictures
        guard pictures.count > 1, let index = pictures.firstIndex(where: { $0.id == picture.id }) else { return nil }
        return index + 1
    }

    private var pictures: some View {
        let session = model.fridgePhoto
        return Section {
            ForEach(session.pictures) { FoodPhotoPicture(drawn: $0.shown ?? $0.drawn, label: "Your picture") }
            if session.room > 0 {
                Picker("Where it is", selection: Binding(get: { session.place }, set: { session.place = $0 })) {
                    ForEach(FoodPlace.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .tint(Brand.inkMuted)
                .disabled(session.isLooking)
                #if os(iOS)
                if PhotoTaker.canTake {
                    Button(session.pictures.isEmpty ? "Take a photo" : "Take another photo", systemImage: "camera") { taking = true }
                        .disabled(session.isLooking)
                }
                #endif
                PhotosPicker(selection: $chosen, maxSelectionCount: session.room, matching: .images) {
                    Label(session.pictures.isEmpty ? "Choose photos" : "Choose more photos", systemImage: "photo.on.rectangle")
                }
                .disabled(session.isLooking)
            }
        } footer: {
            FooterText("Up to \(FridgeFinds.mostPhotos) photos, looked at on this device and never kept. "
                + (model.fridgePhotosOn ? "One goes to Claude only when you look at it and tap Send." : "None is ever sent."))
        }
        .lookRows()
    }
}

/// One food found: its name, how much and its dates, to put right, then It's in or Skip.
private struct FridgeFindSection: View {
    @Environment(AppModel.self) private var model
    let find: FridgeFind
    @State private var problem: String?

    var body: some View {
        Section {
            switch find.state {
            case .waiting: waiting
            case .confirmed:
                NoticeRow("\(find.name) is in", kind: .done)
                change
            case .skipped:
                Text("\(find.name), skipped").foregroundStyle(Brand.inkMuted)
                change
            }
        }
        .lookRows()
    }

    private var change: some View {
        Button("Change it") { model.fridgePhoto.finds.reopen(find.id) }
            .accessibilityLabel("Change \(find.name)")
    }

    @ViewBuilder private var waiting: some View {
        TextField("Food", text: binding(\.name))
            .accessibilityLabel("Food")
        TextField("How much, if you know", text: binding(\.amount), axis: .vertical)
            .accessibilityLabel("How much \(find.name)")
        Toggle("Needs using up", isOn: binding(\.needsUsing))
        dated("Has a use by", "Use by", binding(\.useBy))
        dated("Know when it was bought", "Bought", binding(\.boughtOn), isPast: true)
        if find.needsAgeForAChild, model.mealPeople.contains(where: { $0.mayBeChild }) {
            Text("With no date, it isn't planned for children.")
                .font(.footnote)
                .foregroundStyle(Brand.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let problem { NoticeRow(problem, kind: .warning) }
        Button("It's in") { problem = model.fridgePhoto.finds.confirm(find.id) }
            .accessibilityLabel("\(find.name) is in")
            .accessibilityIdentifier("fridge-in-\(find.name)")
        Button("Skip") {
            problem = nil
            model.fridgePhoto.finds.skip(find.id)
        }
        .accessibilityLabel("Skip \(find.name)")
    }

    /// A date the person gives, off until they do. One put down before is already on, to be seen and confirmed.
    @ViewBuilder private func dated(_ question: String, _ label: String, _ day: Binding<String?>, isPast: Bool = false) -> some View {
        let calendar = Calendar.current
        Toggle(question, isOn: Binding(get: { day.wrappedValue != nil }, set: { day.wrappedValue = $0 ? MealDay.stamp(Date(), calendar: calendar) : nil }))
        if day.wrappedValue != nil {
            let date = Binding(get: { day.wrappedValue.flatMap { MealDay.date($0, calendar: calendar) } ?? Date() },
                               set: { day.wrappedValue = MealDay.stamp($0, calendar: calendar) })
            if isPast {
                DatePicker(label, selection: date, in: ...Date(), displayedComponents: .date)
            } else {
                DatePicker(label, selection: date, displayedComponents: .date)
            }
        }
    }

    /// One part of it, changed in the session and never here.
    private func binding<Value>(_ part: WritableKeyPath<FridgeFind, Value>) -> Binding<Value> {
        Binding(get: { find[keyPath: part] }, set: { value in
            var changed = find
            changed[keyPath: part] = value
            model.fridgePhoto.finds.change(changed)
        })
    }
}
