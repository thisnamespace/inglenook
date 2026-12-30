import InglenookCore
import PhotosUI
import SwiftUI

// Pictures pinned to the screens at home (Michael's decision, 28 Dec 2026), for an adult's own linked phone: what is up now,
// and the one screen a picture is looked at on before it goes. The picture is held in `HomePinSession` and never in a view,
// so a lock takes it.

/// What is up at home, and the way to pin something. One tap takes one down.
struct HomePinsView: View {
    @Environment(AppModel.self) private var model
    @State private var pinning = false

    var body: some View {
        let session = model.homeExtras
        Form {
            HomeExtrasStatus(isRead: session.pins != nil) { await model.readPins() }
            if let pins = session.pins {
                Section {
                    Button("Pin a picture", systemImage: "pin") { pinning = true }
                        .disabled(pins.isFull || session.busy)
                        .accessibilityIdentifier("home-pin-new")
                    if pins.isFull { NoticeRow("Your home has as many up as it can show. Take one down first.") }
                } footer: {
                    FooterText("A flyer, a school note or a drawing. You look at it before it goes, and anyone in the room can see it once it's up.")
                }
                .lookRows()
                up(pins)
            }
        }
        .pushedTitle("Pin a picture at home")
        .lookPage()
        .task { if session.pins == nil { await model.readPins() } }
        .refreshable { await model.readPins() }
        // However it is put away, the picture goes.
        .sheet(isPresented: $pinning, onDismiss: { model.homePins.clear() }) {
            HomePinSheet().environment(model).talksInFront()
        }
        #if DEBUG
        .task {
            guard HomePinSeed.opensSheet, let photo = HomePinSeed.takePhoto() else { return }
            pinning = true
            await model.takePin(photo)
        }
        #endif
    }

    @ViewBuilder private func up(_ pins: HomePins) -> some View {
        Section {
            if pins.pins.isEmpty {
                EmptyState(title: "Nothing pinned", systemImage: "pin", message: "What you pin shows here for as long as it's up.")
            }
            ForEach(pins.pins) { pin in HomePinRow(pin: pin, about: pin.about(in: pins, calendar: .current)) }
        } header: {
            SectionHeader("Up now")
        } footer: {
            FooterText("Read from your home as you look. This phone keeps no copy, and no AI is told what is here.")
        }
        .lookRows()
    }
}

/// One that is up: the picture, how long for, and one tap to take it down.
private struct HomePinRow: View {
    @Environment(AppModel.self) private var model
    let pin: HomePin
    let about: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let image = model.homeExtras.pictures[pin.id] {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: 10))
                    .frame(maxWidth: 320, maxHeight: 220, alignment: .leading)
                    .accessibilityElement()
                    .accessibilityLabel("The picture: \(pin.name)")
                    .accessibilityAddTraits(.isImage)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(pin.name).font(.headline)
                Text(about).font(.footnote).foregroundStyle(Brand.inkMuted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            if pin.canTakeDown {
                Button("Take it down") { Task { await model.takeDownPin(pin) } }
                    .buttonStyle(.bordered)
                    .disabled(model.homeExtras.busy)
                    .accessibilityLabel("Take it down: \(pin.name)")
            } else {
                Text("This phone can't take it down. Someone who looks after your home can, in Home Assistant.")
                    .font(.footnote)
                    .foregroundStyle(Brand.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
        .task { await model.readPinPicture(pin.id) }
    }
}

/// A picture before it goes up: exactly what goes, who can see it, what plain checks found, when it comes down and one tap to
/// pin it. What was read off it is offered as Capture offers it, each waiting for its own tap (rule 4).
struct HomePinSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: PhotosPickerItem?
    @State private var cropping = false
    @State private var form: CaptureForm?
    #if os(iOS)
    private enum Camera: String, Identifiable {
        case page, photo
        var id: String { rawValue }
    }

    @State private var camera: Camera?
    #endif

    var body: some View {
        let session = model.homePins, extras = model.homeExtras
        NavigationStack {
            Form {
                if session.isUp {
                    Section { NoticeRow("It's up at home.", kind: .done) }.lookRows()
                } else {
                    if extras.pins == nil || extras.note?.failed == true {
                        HomeExtrasStatus(isRead: extras.pins != nil) { await model.readPins() }
                    }
                    if session.whole == nil {
                        start
                    } else {
                        picture
                        before
                        if let pins = extras.pins {
                            details(pins)
                            go(pins)
                        }
                    }
                }
                found
            }
            .lookPage()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(session.isUp ? "Pinned" : "Pin a picture")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.isUp ? "Done" : "Cancel") { dismiss() }
                }
            }
        }
        .task {
            if session.whole != nil, session.picture == nil, !session.isLooking { model.lookAtPin() }
            if extras.pins == nil { await model.readPins() }
        }
        .onChange(of: chosen) { _, picked in
            guard let picked else { return }
            chosen = nil
            Task {
                if let photo = try? await picked.loadTransferable(type: Data.self) {
                    await model.takePin(photo)
                } else {
                    model.homePins.say("Inglenook couldn't read that picture. Try another one.")
                }
            }
        }
        .sheet(isPresented: $cropping) {
            FoodPhotoCropView(whole: model.homePins.whole, hint: "Drag the corners to what should show.") { model.lookAtPin(crop: $0) }
                .environment(model)
                .talksInFront()
        }
        // The same forms Capture opens. Saving one is the tap it waits for.
        .sheet(item: $form) { open in
            Group {
                switch open.kind {
                case .event(let seed): EventEditorView(seed: seed, onSaved: { _ in drop(open.draftID) })
                case .keptEvent(let kept): EventEditorView(kept: kept, onSaved: { _ in drop(open.draftID) })
                case .reminder(let seed): ReminderEditorView(seed: seed, onSaved: { drop(open.draftID) })
                case .keptReminder(let kept): ReminderEditorView(kept: kept, onSaved: { drop(open.draftID) })
                case .bill(let subject): BillForm(subject: subject, onSaved: { drop(open.draftID) })
                }
            }
            .talksInFront()
        }
        #if os(iOS)
        .fullScreenCover(item: $camera) { camera in
            Group {
                switch camera {
                case .page: PageScanner { pages in taken(pages.first) }
                case .photo: PhotoTaker { photo in taken(photo) }
                }
            }
            .ignoresSafeArea()
        }
        #else
        .frame(minWidth: 460, minHeight: 560)
        #endif
    }

    private func taken(_ photo: Data?) {
        #if os(iOS)
        camera = nil
        #endif
        guard let photo else { return }
        Task { await model.takePin(photo) }
    }

    // MARK: Starting

    private var start: some View {
        Section {
            #if os(iOS)
            if PageScanner.canScan {
                Button("Scan a page", systemImage: "doc.viewfinder") { camera = .page }
                    .accessibilityHint("Finds the edges of the page and straightens it")
            }
            if PhotoTaker.canTake {
                Button("Take a photo", systemImage: "camera") { camera = .photo }
            }
            #endif
            PhotosPicker(selection: $chosen, matching: .images) {
                Label("Choose a picture", systemImage: "photo.on.rectangle")
            }
            if let note = model.homePins.note { NoticeRow(note, kind: .warning) }
        } footer: {
            FooterText("You see exactly what goes before it does. A photo you take here isn't added to your library.")
        }
        .lookRows()
    }

    // MARK: Looking at it

    private var picture: some View {
        let session = model.homePins
        return Section {
            if let shown = session.shown { FoodPhotoPicture(drawn: shown, label: "The picture that will go up") }
            if session.isLooking { ProgressView("Looking at it on this device") }
            if let note = session.note { NoticeRow(note, kind: .warning) }
            Group {
                Button("Straighten the page", systemImage: "perspective") { model.straightenPin() }
                Button("Turn it", systemImage: "rotate.right") { model.turnPin() }
                // Last, since either of the others starts again from the whole picture.
                Button("Crop it", systemImage: "crop") { cropping = true }
            }
            .disabled(session.isLooking || model.homeExtras.busy)
        } footer: {
            FooterText("Exactly this goes, drawn again with nothing of where or when it was taken.")
        }
        .lookRows()
    }

    private var before: some View {
        Section {
            NoticeRow("Anyone in the room can see it.")
            ForEach(model.homePins.warnings, id: \.self) { NoticeRow($0.words, kind: .warning) }
        } header: {
            SectionHeader("Before it goes up")
        } footer: {
            FooterText("Checked on this device, which can miss things.")
        }
        .lookRows()
    }

    private func details(_ pins: HomePins) -> some View {
        let session = model.homePins, calendar = Calendar.current
        let chosen = session.screens ?? pins.screens(namedIn: session.askedFor)
        return Section {
            TextField("What it is, if you like", text: Binding(get: { session.title }, set: { session.title = $0 }))
                .accessibilityLabel("What it is")
                .accessibilityIdentifier("home-pin-title")
            Toggle(session.until.map { "Take it down after \(HomePinDay.words($0, calendar: calendar))" } ?? "Take it down after a day you choose",
                   isOn: Binding(get: { session.comesDown }, set: { session.choose(comesDown: $0) }))
                .accessibilityIdentifier("home-pin-comes-down")
            if session.comesDown {
                DatePicker("Last day", selection: Binding(get: { session.lastDay }, set: { session.choose(lastDay: $0) }),
                           in: calendar.startOfDay(for: Date())..., displayedComponents: .date)
            }
            if pins.screens.count == 1, let only = pins.screens.first {
                ValueRow("Screen", value: only.name)
            } else {
                ForEach(pins.screens) { screen in
                    Toggle("On \(screen.name)", isOn: Binding(get: { chosen.contains(screen.id) }, set: { on in
                        session.screens = on ? chosen.union([screen.id]) : chosen.subtracting([screen.id])
                    }))
                }
            }
        } footer: {
            FooterText(session.comesDown ? "Your home takes it down by itself. You can take it down sooner." : "It stays up until someone takes it down.")
        }
        .lookRows()
        .disabled(model.homeExtras.busy)
    }

    private func go(_ pins: HomePins) -> some View {
        let session = model.homePins, busy = model.homeExtras.busy
        return Section {
            if pins.isFull { NoticeRow("Your home has as many up as it can show. Take one down first.", kind: .warning) }
            Button(busy ? "Asking your home" : "Pin it at home", systemImage: "pin") { Task { await model.pinAtHome() } }
                .disabled(busy || session.isLooking || session.picture == nil || pins.isFull)
                .accessibilityIdentifier("home-pin-yes")
        } footer: {
            FooterText("It goes to your home and nowhere else, sealed on the way. No AI sees it, and this phone keeps no copy.")
        }
        .lookRows()
    }

    // MARK: What is on it

    @ViewBuilder private var found: some View {
        let session = model.homePins
        if model.captureOn, !session.drafts.isEmpty {
            Section {
                ForEach(session.drafts) { draft in
                    CaptureDraftRow(draft: draft) { seed in
                        form = CaptureForm(draftID: draft.id, kind: .event(seed))
                    } onReminder: {
                        form = CaptureForm(draftID: draft.id, kind: .reminder(
                            ReminderSeed(person: draft.person, title: draft.title, due: draft.start, dueHasTime: !draft.isAllDay)))
                    } onSkip: { drop(draft.id) }
                }
            } header: {
                SectionHeader("Also on it")
            } footer: {
                FooterText("Add opens the form filled in, and nothing is added until you save it.")
            }
            .lookRows()
        }
    }

    private func drop(_ draftID: String) { model.homePins.drafts.removeAll { $0.id == draftID } }
}

/// In Capture, under what was read: the same picture can go up at home. Absent unless this phone may pin.
struct CapturePinSection: View {
    @Environment(AppModel.self) private var model
    /// Pictures shared to Inglenook, whose words came without them.
    let shared: [CapturePicture]
    @State private var pinning = false

    var body: some View {
        // It stays while the sheet is open, since the picture is let go once it is up.
        if model.canPinAtHome, pinning || model.homePins.whole != nil || !shared.isEmpty {
            Section {
                Button("Pin it at home", systemImage: "pin") {
                    Task {
                        if model.homePins.whole == nil { await model.findSharedPin(shared) }
                        pinning = true
                    }
                }
                .accessibilityIdentifier("capture-pin")
                .sheet(isPresented: $pinning, onDismiss: { model.homePins.putAway() }) {
                    HomePinSheet().environment(model).talksInFront()
                }
            } footer: {
                FooterText("Puts the picture on the screens at home, once you've looked at it.")
            }
            .lookRows()
        }
    }
}
