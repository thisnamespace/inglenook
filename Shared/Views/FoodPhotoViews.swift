import InglenookCore
import PhotosUI
import SwiftUI

// Food photos (docs/plans/health.md, H6): Meals, Recipes and choices, Food photos, and the sheet a meal is logged on.
// For the adult whose device it is. The picture, the foods and the figures live in `FoodPhotoSession`, never
// in a view, so a lock takes them all.

/// Meals, Recipes and choices, Food photos, and the source's screen in Connections: the switch, this week, and the model.
struct FoodPhotosView: View {
    @Environment(AppModel.self) private var model
    @State private var logging = false
    @State private var note: String?
    #if DEBUG
    @State private var opened = false
    #endif

    var body: some View {
        let on = model.foodPhotosOn
        Form {
            if on, model.numbersHidden {
                Section {
                    Text("Your health numbers are out of sight, so meals aren't logged or counted here.")
                    Button("Show my health numbers") { Task { await model.setNumbersHidden(false) } }
                }
                .lookRows()
            } else if on, let person = model.foodPhotoPerson {
                week(person)
                FoodMonthsSection(person: person)
            }
            Section {
                if let problem = FoodPhotos.problem(in: model.vault.profiles) {
                    NoticeRow(problem, kind: .warning)
                    WhoYouAreRows(adultsOnly: true)
                }
                Toggle("Food photos", isOn: Binding(get: { on }, set: { value in Task { await model.setFoodPhotos(on: value) } }))
                    .disabled(model.foodPhotoPerson == nil)
                AddressRow("A picture you send goes to", address: FoodPhotoAsk.host)
                HowThisWorksLink(paragraphs: [
                    "For your own meals only. There are no figures for a child.",
                    "The photo is drawn again as a small picture, with nothing of where or when it was taken, or on what. That copy is held in memory while you use it, and it goes when you save, cancel, or Inglenook locks. Your photo library isn't added to or changed.",
                    "Apple's on-device model names the foods, or you type them in. You put them and the amounts right, and the range is worked out here from the UK food tables.",
                    "Ask Claude is there if you'd like another opinion. The picture is checked on this device first. One with a face, a person, a document, a screen or a code in it can't be sent, and neither can one that couldn't be checked. Crop it and it is checked again.",
                    "The first time, you see the exact picture before it goes. Faces, pages and codes are covered first. It is one picture and one question, with your own Claude key. Each send is in the Sent log, without the picture.",
                    "What is kept: each meal's name and day, and whether you marked it as a takeaway or a snack, for 35 days, on this device only. Then only each month's counts stay, until you delete them: how many meals, takeaways and snacks. Never a figure.",
                    PlateEstimate.about
                ])
            } footer: {
                FooterText("Off until you switch it on. The foods are named on this device. A picture goes to Claude only if you ask, look at it and tap Send.")
            }
            .lookRows()
            if on {
                Section {
                    FoodPhotoModelRow()
                } footer: {
                    FooterText("The Claude model asked, if you ask one.")
                }
                .lookRows()
                if !model.foodPhotosReachHealth {
                    Section {
                        SourceSettingsLink(id: .health) { Text("Apple Health: nutrition") }
                    } footer: {
                        FooterText("At Read and write, a figure you confirm can go to Apple Health.")
                    }
                    .lookRows()
                }
            }
        }
        .pushedTitle("Food photos")
        .lookPage()
        // Swiped away counts as Cancel: the picture goes.
        .sheet(isPresented: $logging, onDismiss: { model.foodPhoto.clear() }) {
            FoodPhotoSheet().environment(model).talksInFront()
        }
        #if DEBUG
        .task {
            guard FoodPhotoSeed.opensSheet, !opened, let photo = FoodPhotoSeed.photo else { return }
            opened = true
            logging = true
            await model.takeFoodPhoto(photo)
        }
        #endif
    }

    private func week(_ person: FamilyProfile) -> some View {
        let meals = model.vault.foodLog.meals(for: person.id, on: MealDay.week(of: Date(), calendar: .current))
        return Section {
            Button("Log a meal from a photo", systemImage: "camera") {
                note = nil
                logging = true
            }
            .accessibilityIdentifier("food-photo-log")
            Text(FoodPhotos.weekLine(meals))
            ForEach(meals) { FoodPhotoMealRow(meal: $0) }
                .onDelete { offsets in
                    let gone = offsets.compactMap { meals.indices.contains($0) ? meals[$0] : nil }
                    Task { for meal in gone { note = await model.removeFoodPhotoMeal(meal) } }
                }
            if let note { NoticeRow(note, kind: .problem) }
        } header: {
            SectionHeader("This week")
        } footer: {
            FooterText(FoodPhotos.weekFooter + (meals.isEmpty ? "" : " Deleting one takes out what Inglenook wrote for it in Apple Health too."))
        }
        .lookRows()
    }
}

/// One meal logged: its name, its day and its mark.
private struct FoodPhotoMealRow: View {
    let meal: PhotoMeal

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(meal.title.isEmpty ? "A meal" : meal.title)
            Text(details).font(.footnote).foregroundStyle(Brand.inkMuted)
        }
        .accessibilityElement(children: .combine)
    }

    private var details: String {
        let day = MealDay.date(meal.day, calendar: .current)?.formatted(.dateTime.weekday(.wide).day().month(.wide)) ?? meal.day
        return [day, meal.mark?.label, meal.inHealth ? "in Apple Health" : nil].compactMap { $0 }.joined(separator: ", ")
    }
}

/// The months that have ended, one under another beneath the week: counts, and nothing else.
private struct FoodMonthsSection: View {
    @Environment(AppModel.self) private var model
    let person: FamilyProfile

    /// A year of them here. What Inglenook knows has them all.
    private static let most = 12

    var body: some View {
        let months = model.vault.foodLog.months(for: person.id, now: Date(), calendar: .current).prefix(Self.most)
        if !months.isEmpty {
            Section {
                ForEach(months) { month in
                    Text(month.line(now: Date(), calendar: .current)).fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                SectionHeader("Month by month")
            } footer: {
                FooterText(FoodPhotos.monthsFooter + " Delete them in Settings, Privacy, What Inglenook knows.")
            }
            .lookRows()
        }
    }
}

/// The Claude model for food photos, here and under Settings, AI, For each feature.
struct FoodPhotoModelRow: View {
    @Environment(AppModel.self) private var model
    /// A photo of the fridge goes to the same model.
    var label = "Food photos ask"

    var body: some View {
        let vault = model.vault
        let names = BrainRouting.names(vault.foodPhotoModels, of: .claude)
        Picker(label, selection: Binding(get: { vault.foodPhotoModel }, set: { model.setFoodPhotoModel($0) })) {
            ForEach(vault.foodPhotoModels, id: \.self) { Text(names[$0] ?? $0).tag($0) }
        }
        .tint(Brand.inkMuted)
    }
}

/// One meal, from a photo or typed: the picture, the foods, the range, and Save.
struct FoodPhotoSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: PhotosPickerItem?
    @State private var taking = false
    @State private var cropping = false
    @State private var sending = false
    @State private var card: DistressCardRequest?
    /// Whether the card is `EatingSupport`'s, with Beat first, or the wider one.
    @State private var aboutEating = true

    var body: some View {
        let session = model.foodPhoto
        NavigationStack {
            Form {
                if let saved = session.saved {
                    done(saved)
                } else if session.draft.needsCare || model.numbersHidden {
                    care
                } else if !session.hasStarted {
                    start
                } else {
                    if let eaten = session.eaten {
                        Section { NoticeRow(FoodPhotos.awayLine(eaten: eaten, calendar: .current)) }.lookRows()
                    }
                    if let shown = session.shown { picture(shown) }
                    notes
                    foods
                    if session.whole != nil { claude }
                    estimate
                    if session.draft.foodsConfirmed { details }
                }
            }
            .lookPage()
            .scrollDismissesKeyboard(.interactively)
            .numberPadDone()
            .navigationTitle(session.saved == nil ? "Log a meal" : "Saved")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            // Saved, there is nothing left to cancel.
            .wayOut(session.saved == nil ? .cancel(hasChanges: session.hasChanges) : .close)
        }
        .onChange(of: chosen) { _, picked in
            guard let picked else { return }
            chosen = nil
            Task {
                if let photo = try? await picked.loadTransferable(type: Data.self) {
                    await model.takeFoodPhoto(photo)
                } else {
                    model.foodPhoto.say("Inglenook couldn't read that picture. Try another one, or type the foods in.")
                }
            }
        }
        .onChange(of: session.draft.needsCare) { _, needed in
            guard needed else { return }
            aboutEating = !session.draft.foods.contains { DistressCheck.spots($0.name) }
            // Nothing about this meal is kept, on Home either.
            if let waiting = session.awayID { model.putAwayResult(waiting) }
            if aboutEating { HealthNumbers.shared.hide() }
            card = DistressCardRequest()
        }
        .sheet(isPresented: $cropping) {
            FoodPhotoCropView(whole: model.foodPhoto.whole) { model.lookAtFoodPhoto(crop: $0) }.environment(model).talksInFront()
        }
        .sheet(isPresented: $sending) { FoodPhotoSendView().environment(model).talksInFront() }
        .sheet(item: $card) { DistressCardView(carryOn: $0.carryOn, about: aboutEating ? .eating : .distress) }
        #if os(iOS)
        .fullScreenCover(isPresented: $taking) {
            PhotoTaker { photo in
                taking = false
                if let photo { Task { await model.takeFoodPhoto(photo) } }
            }
            .ignoresSafeArea()
        }
        #else
        .frame(minWidth: 460, minHeight: 560)
        #endif
    }

    // MARK: Starting

    private var start: some View {
        Section {
            #if os(iOS)
            if PhotoTaker.canTake {
                Button("Take a photo", systemImage: "camera") { taking = true }
            }
            #endif
            PhotosPicker(selection: $chosen, matching: .images) {
                Label("Choose a photo", systemImage: "photo.on.rectangle")
            }
            Button("Type it in instead", systemImage: "keyboard") { model.foodPhoto.startTyping() }
            if let note = model.foodPhoto.note { NoticeRow(note, kind: .problem) }
        } footer: {
            FooterText("The photo is looked at on this device and never kept.")
        }
        .lookRows()
    }

    private func picture(_ shown: FoodPhotoOnDevice.Drawn) -> some View {
        let session = model.foodPhoto
        return Section {
            FoodPhotoPicture(drawn: shown, label: "Your picture of the meal")
            Button("Crop the picture", systemImage: "crop") { cropping = true }
                .disabled(session.busy != nil)
            if let digits = session.findings?.productBarcode {
                NavigationLink("Look up its label by the barcode") { FoodLabelsView(digits: digits) }
            }
        }
        .lookRows()
    }

    @ViewBuilder private var notes: some View {
        let session = model.foodPhoto
        if session.busy != nil || session.note != nil {
            Section {
                if let busy = session.busy { ProgressView(busy.words) }
                if let note = session.note { NoticeRow(note) }
            }
            .lookRows()
        }
    }

    // MARK: The foods

    private var foods: some View {
        let session = model.foodPhoto
        let draft = session.draft
        return Section {
            ForEach(draft.foods) { food in
                PlateFoodRow(food: food)
            }
            if draft.foods.count < PlateFood.maxFoods {
                Button("Add a food", systemImage: "plus") { session.draft.addFood() }
            }
            if draft.foodsConfirmed {
                NoticeRow("Foods and amounts confirmed", kind: .done)
            } else {
                Button("These foods and amounts are right") { session.draft.confirmFoods() }
                    .disabled(!draft.canConfirmFoods || session.busy != nil)
                    .accessibilityIdentifier("food-photo-confirm")
            }
        } header: {
            SectionHeader("On the plate")
        } footer: {
            FooterText("Put right anything that's wrong, and give each food an amount in grams.")
        }
        .lookRows()
        .disabled(session.busy == .asking || session.busy == .saving)
    }

    // MARK: Asking Claude

    @ViewBuilder private var claude: some View {
        let session = model.foodPhoto
        Section {
            if model.vault.brainKey(for: .claude) == nil {
                Text("Asking Claude needs your own Claude key.")
                NavigationLink("Add your Claude key") { BrainKeyView(kind: .claude) }
            } else if let checked = session.checked {
                if let covered = PictureCovered.words(session.findings?.covered ?? []) { NoticeRow(covered) }
                Button("Ask Claude") {
                    // The exact picture first, the first time. It is on this page too.
                    if model.vault.foodLog.hasSent(.food) { model.sendFoodPhoto(checked) } else { sending = true }
                }
                    .disabled(session.busy != nil)
                    .accessibilityIdentifier("food-photo-ask")
            } else if let findings = session.findings {
                // Why not, and the way on. There is no button that sends it anyway.
                ForEach(FoodPhotoCheck.stops(findings), id: \.self) { NoticeRow($0.words, kind: .warning) }
                Button("Crop the picture") { cropping = true }
                    .disabled(session.busy != nil)
            } else {
                Text("Ask Claude is here once the picture has been checked.").foregroundStyle(Brand.inkMuted)
            }
        } header: {
            SectionHeader("Another opinion")
        } footer: {
            FooterText(model.vault.foodLog.hasSent(.food)
                ? "The picture above goes to Claude, made by Anthropic, when you tap Ask Claude. Nothing else goes with it."
                : "You see the exact picture first, and nothing goes until you tap Send.")
        }
        .lookRows()
    }

    // MARK: The range

    @ViewBuilder private var estimate: some View {
        let draft = model.foodPhoto.draft
        if !draft.named.isEmpty {
            Section {
                if let range = draft.estimate() {
                    Text(range.words).font(.headline).foregroundStyle(Color.primary)
                    if let left = range.uncountedWords { Text(left) }
                } else {
                    Text("No range yet: give the foods an amount.").foregroundStyle(Brand.inkMuted)
                }
            } header: {
                SectionHeader("Calories, roughly")
            } footer: {
                FooterText(PlateEstimate.about)
            }
            .lookRows()
        }
    }

    // MARK: Saving

    @ViewBuilder private var details: some View {
        let session = model.foodPhoto
        let planned = model.foodPhotoPlanned
        Section {
            if !planned.isEmpty {
                Picker("Which meal is it?", selection: Binding(get: { session.which }, set: { session.which = $0 })) {
                    Text("Choose").tag(FoodPhotoSession.Which.notSaid)
                    ForEach(planned) { dish in
                        Text("\(dish.slot.label): \(dish.title)").tag(FoodPhotoSession.Which.planned(dish.id))
                    }
                    Text("Not on the plan").tag(FoodPhotoSession.Which.notPlanned)
                }
                .tint(Brand.inkMuted)
            }
            Picker("Mark it as", selection: Binding(get: { session.mark }, set: { session.mark = $0 })) {
                Text("Neither").tag(PhotoMealMark?.none)
                ForEach(PhotoMealMark.allCases, id: \.self) { Text($0.label).tag(PhotoMealMark?.some($0)) }
            }
            .tint(Brand.inkMuted)
        } header: {
            SectionHeader("The meal")
        } footer: {
            FooterText(planned.isEmpty ? "Marks are only counted."
                       : "If it's on \(session.eaten == nil ? "today's" : "that day's") plan, this takes its place, so it counts once.")
        }
        .lookRows()

        Section {
            if model.foodPhotosReachHealth {
                Toggle("Save a figure to Apple Health", isOn: Binding(get: { session.toHealth }, set: { session.toHealth = $0 }))
                if session.toHealth {
                    TextField("Kilocalories", text: Binding(get: { session.draft.figureText }, set: { session.draft.setFigure($0) }))
                        .accessibilityLabel("The figure to save, in kilocalories")
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                }
            }
            Button(saveTitle) { Task { await model.saveFoodPhoto() } }
                .disabled(!model.canSaveFoodPhoto)
                .accessibilityIdentifier("food-photo-save")
        } footer: {
            FooterText(model.foodPhotosReachHealth
                       ? "Only the figure you save goes to Health. If a diet app logs this meal too, Health will hold it twice."
                       : "Logged here by name, with no figure.")
        }
        .lookRows()
    }

    private var saveTitle: String {
        guard model.foodPhotosReachHealth, model.foodPhoto.toHealth, let figure = model.foodPhoto.draft.figure else { return "Save the meal" }
        return "Save the meal and \(TrackPick.calories.text(Double(figure)))"
    }

    private func done(_ saved: FoodPhotoSession.Saved) -> some View {
        Section {
            NoticeRow(saved.figure.map { "\(saved.meal.title): \(TrackPick.calories.text(Double($0))) saved to Apple Health" } ?? "\(saved.meal.title) logged", kind: .done)
            if let note = model.foodPhoto.note { NoticeRow(note, kind: .problem) }
            Button("Undo") { Task { await model.undoFoodPhoto() } }
                .accessibilityIdentifier("food-photo-undo")
        } footer: {
            FooterText("The picture has gone. Undo takes back only what Inglenook saved.")
        }
        .lookRows()
    }

    // MARK: Care

    /// In place of everything with a figure on it, once the words typed suggest a hard time with eating.
    private var care: some View {
        Section {
            Text("The figures are hidden for this meal, and nothing about it is kept or sent.")
            Button(aboutEating ? EatingSupport.linkTitle : DistressCard.linkTitle) { card = DistressCardRequest() }
            Button("Start again") { model.foodPhoto.clear() }
        }
        .lookRows()
    }
}

/// The foods Claude named while the person was away, on the screen they are always checked on. The picture has gone.
struct AwayPlateView: View {
    @Environment(AppModel.self) private var model

    var body: some View { FoodPhotoSheet().onDisappear { model.foodPhoto.clear() } }
}

/// A food and its amount, each to put right. Side by side, or one over the other at the largest text.
private struct PlateFoodRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let food: PlateFood

    var body: some View {
        let session = model.foodPhoto
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            TextField("Food, such as boiled rice", text: Binding(get: { food.name }, set: { session.draft.rename(food.id, to: $0) }))
                .accessibilityLabel("Food")
                .frame(maxWidth: .infinity)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                TextField("How much", text: Binding(get: { food.grams.map(String.init) ?? "" },
                                                    set: { session.draft.setGrams(Int($0.filter { $0.isASCII && $0.isNumber }.prefix(4)), of: food.id) }))
                    .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                    .frame(minWidth: 60, maxWidth: typeSize.isAccessibilitySize ? .infinity : 90)
                    .accessibilityLabel("Grams of \(food.isBlank ? "this food" : food.tidyName)")
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                Text("g").foregroundStyle(Brand.inkMuted).accessibilityHidden(true)
            }
            Button(role: .destructive) { session.draft.remove(food.id) } label: {
                Image(systemName: "minus.circle").frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Remove \(food.isBlank ? "this food" : food.tidyName)")
        }
    }
}

/// What Inglenook knows: the meals logged from a photo, and the model chosen, to delete (rule 6).
struct FoodPhotosKnownSection: View {
    @Environment(AppModel.self) private var model
    @State private var note: String?

    var body: some View {
        let kept = model.vault.foodLog
        let months = kept.months(now: Date(), calendar: .current)
        if kept != .empty {
            Section {
                ForEach(kept.meals) { FoodPhotoMealRow(meal: $0) }
                    .onDelete { offsets in
                        let gone = offsets.compactMap { kept.meals.indices.contains($0) ? kept.meals[$0] : nil }
                        Task { for meal in gone { note = await model.removeFoodPhotoMeal(meal) } }
                    }
                if let chosen = kept.model {
                    ValueRow("Claude model for food photos", value: chosen)
                }
                if !months.isEmpty {
                    if model.numbersHidden {
                        Text("Each month's counts, out of sight with your health numbers")
                    } else {
                        ForEach(months) { month in Text(month.line(now: Date(), calendar: .current)).fixedSize(horizontal: false, vertical: true) }
                            .onDelete { offsets in
                                let gone = offsets.compactMap { months.indices.contains($0) ? months[$0].id : nil }
                                model.update { vault in gone.forEach { vault.foodLog.forgetMonth($0) } }
                            }
                    }
                    DangerButton("Delete the monthly counts") {
                        model.update { $0.foodLog.forgetAllMonths(now: Date(), calendar: .current) }
                    }
                }
                if let note { NoticeRow(note, kind: .problem) }
                DangerButton("Delete them all") { Task { note = await model.forgetFoodPhotos() } }
            } header: {
                SectionHeader("Food photos")
            } footer: {
                FooterText("Each meal's name, day and mark, for 35 days, and then only each month's counts. Deleting a meal also takes out what Inglenook wrote for it in Apple Health.")
            }
            .lookRows()
        }
    }
}
