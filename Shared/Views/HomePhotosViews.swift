import InglenookCore
import SwiftUI

// The family's shared photos, by way of the home (30 Dec 2026): looking for some, this day in other years, albums worth
// making and "Remember this?". Only on an adult's phone, only when somebody opens it, and never a notification. The
// pictures are held in memory while they are shown and go when Inglenook locks.

struct HomePhotosView: View {
    @Environment(AppModel.self) private var model
    @State private var words = ""

    var body: some View {
        let session = model.homePhotos
        Form {
            HomePhotosCard()
            if model.photosAtHomeOn {
                HomePhotoNoteSection()
                look(session)
                if let found = session.found { results(found, session) }
                more(session)
            }
        }
        .pushedTitle("Photos at home")
        .lookPage()
        .task { if model.homeAbilitySession.list == nil { await model.readAbilities() } }
    }

    private func look(_ session: HomePhotoSession) -> some View {
        Section {
            TextField("Who, what, where or when", text: $words)
                .submitLabel(.search)
                .onSubmit(search)
                .accessibilityLabel("What to look for")
                .accessibilityIdentifier("home-photo-words")
            Button(session.isAsking ? "Asking your home" : "Look", action: search)
                .disabled(session.isAsking || words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } header: {
            SectionHeader("Look for photos")
        } footer: {
            FooterText("Such as \u{201C}Gran at the beach last summer\u{201D}. Or say it in the conversation, starting with \u{201C}photos of\u{201D}.")
        }
        .lookRows()
    }

    private func search() {
        let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        Task { await model.lookForPhotos(HomePhotos.values(from: text, now: Date(), calendar: .current)) }
    }

    private func results(_ found: HomeAnswer, _ session: HomePhotoSession) -> some View {
        let items = found.shapes.flatMap(\.items)
        return Section {
            if items.isEmpty { NoticeRow("No shared photos like that.") }
            HomePhotoGrid(items: items)
            if found.next != nil { Button("Show more") { Task { await model.morePhotos() } }.disabled(session.isAsking) }
        } header: {
            SectionHeader("Found")
        }
        .lookRows()
    }

    private func more(_ session: HomePhotoSession) -> some View {
        Section {
            if model.photoAbility(.thisDay) != nil { NavigationLink("This day in other years") { HomeThisDayView() } }
            if model.photoAbility(.albums) != nil { NavigationLink("Albums worth making") { HomeAlbumsView() } }
            if model.asksAboutPhotos { NavigationLink("Remember this?") { HomeRememberView() }.accessibilityIdentifier("remember-this") }
        }
        .lookRows()
    }
}

/// What the photo abilities do, and one switch for all of them.
private struct HomePhotosCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let offered = model.homeAbilitySession.list.map { HomePhotos.offered(in: $0) } ?? []
        let isOn = model.photosAtHomeOn
        Section {
            if offered.isEmpty, !isOn {
                NoticeRow(model.homeAbilitySession.problem ?? (model.homeAbilitySession.list == nil ? "Asking your home." : "Your home doesn't offer photos to this phone."))
            } else {
                if !isOn { ForEach(offered) { Text("\($0.name): \($0.about)").fixedSize(horizontal: false, vertical: true) } }
                HomeSayingsRow(abilities: offered)
                Toggle(isOn ? "On" : "Yes, switch this on", isOn: Binding(get: { isOn }, set: { model.setPhotosAtHome($0, offered) }))
                    .accessibilityLabel("Photos at home, on")
                    .accessibilityIdentifier("home-photos-yes")
            }
        } footer: {
            FooterText("Only albums you both share, and never screenshots, documents or hidden photos. Pictures aren't kept on this phone, and no AI off it ever sees one or hears about it. Words you give a photo are saved with it at home. Anything that changes a photo or an album waits for your tap.")
        }
        .lookRows()
    }
}

/// What the last change did, with the way back.
private struct HomePhotoNoteSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let session = model.homePhotos
        if session.note != nil || session.made != nil || session.fact != nil {
            Section {
                if let note = session.note { NoticeRow(note.words, kind: note.failed ? .problem : .done) }
                if session.made != nil {
                    Button("Undo") { Task { await model.undoPhotoChange() } }
                        .disabled(session.isAsking)
                        .accessibilityIdentifier("home-photo-undo")
                }
                if let fact = session.fact { HomeFactOffer(fact: fact) { model.answerPhotoFact(keep: $0) } }
            }
            .lookRows()
        }
    }
}

/// Small pictures in a grid, each opening larger.
struct HomePhotoGrid: View {
    @Environment(AppModel.self) private var model
    let items: [HomeItem]
    @State private var opened: HomeItem?

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
            ForEach(items) { item in
                Button { opened = item } label: {
                    HomePhotoSquare(item: item)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(HomePhotos.title(item, calendar: .current))
                .accessibilityHint("Shows it larger")
            }
        }
        .padding(.vertical, 4)
        .sheet(item: $opened) { HomePhotoSheet(item: $0).talksInFront() }
    }
}

private struct HomePhotoSquare: View {
    @Environment(AppModel.self) private var model
    let item: HomeItem

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image = model.homeAbilitySession.image(item.picture) {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                } else {
                    Image(systemName: "photo").foregroundStyle(Brand.inkMuted)
                }
            }
            .background(Brand.tileWash)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .contentShape(.rect)
    }
}

/// One photo as large as there is room for.
struct HomePhotoSheet: View {
    @Environment(AppModel.self) private var model
    let item: HomeItem
    @State private var large: HomePicture?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let image = model.homeAbilitySession.image(large ?? item.picture) {
                        Image(decorative: image, scale: 1).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    Text(HomePhotos.title(item, calendar: .current)).font(.headline)
                    if let note = item.note { Text(note) }
                    if let problem { Text(problem).font(.footnote).foregroundStyle(Brand.inkMuted) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle("Photo")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { CloseToolbarItem() }
        }
        .task {
            guard model.photoAbility(.picture) != nil else { return }
            do { large = try await model.largePhoto(item.id) } catch { problem = AppModel.abilityWords(error, during: .asking) }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 460)
        #endif
    }
}

struct HomeThisDayView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let session = model.homePhotos
        Form {
            HomePhotoNoteSection()
            Section {
                if let items = session.thisDay {
                    if items.isEmpty { EmptyState(title: "Nothing on this day", systemImage: "photo", message: "There are no shared photos from this day in other years.") }
                    HomePhotoGrid(items: items)
                } else {
                    NoticeRow(model.photosAtHomeOn ? "Asking your home." : SharedPhotoProblem.off.message)
                }
            }
            .lookRows()
        }
        .pushedTitle("This day in other years")
        .lookPage()
        .task { if session.thisDay == nil { await model.lookAtThisDay() } }
        .refreshable { await model.lookAtThisDay() }
    }
}

/// Albums worth making. Each has a name from what this phone knows of those days, to change before it goes.
struct HomeAlbumsView: View {
    @Environment(AppModel.self) private var model
    @State private var names: [String: String] = [:]

    var body: some View {
        let session = model.homePhotos
        Form {
            HomePhotoNoteSection()
            if let groups = session.groups {
                if groups.isEmpty {
                    Section { EmptyState(title: "No albums to suggest", systemImage: "rectangle.stack", message: "When there are enough shared photos from one day or place, they show here.") }
                        .lookRows()
                }
                ForEach(groups) { group in album(group, session) }
            } else {
                Section { NoticeRow(model.photosAtHomeOn ? "Asking your home." : SharedPhotoProblem.off.message) }.lookRows()
            }
        }
        .pushedTitle("Albums worth making")
        .lookPage()
        .task { if session.groups == nil { await model.lookForAlbums() } }
        .refreshable { await model.lookForAlbums() }
    }

    private func album(_ group: HomeItem, _ session: HomePhotoSession) -> some View {
        let name = Binding(get: { names[group.id] ?? model.albumName(for: group) }, set: { names[group.id] = $0 })
        return Section {
            if let image = model.homeAbilitySession.image(group.picture) {
                Image(decorative: image, scale: 1).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 220).clipShape(RoundedRectangle(cornerRadius: 8))
            }
            if let count = group.count { Text(count == 1 ? "1 photo" : "\(count) photos").foregroundStyle(Brand.inkMuted) }
            TextField("Name", text: name, axis: .vertical).lineLimit(1...3).accessibilityLabel("Name of the album")
            Button("Make this album") { Task { await model.makeAlbum(group, named: name.wrappedValue) } }
                .disabled(session.isAsking || !model.vault.policy.allows(.write, on: .homeAbilities) || model.photoAbility(.makeAlbum) == nil
                    || name.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("Make the album \(name.wrappedValue)")
            if !model.vault.policy.allows(.write, on: .homeAbilities) { NoticeRow("Switch on Let it change things, in From your home, to make one.") }
        } footer: {
            FooterText("The name comes from your days out, birthdays and visits, worked out on this phone. Your home is sent only the name you tap.")
        }
        .lookRows()
    }
}

/// A few photos, one at a time, each with one short question.
struct HomeRememberView: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""

    var body: some View {
        let session = model.homePhotos
        Form {
            HomePhotoNoteSection()
            if !model.asksAboutPhotos {
                Section { NoticeRow(model.photosAtHomeOn ? "Your home can't do this yet." : SharedPhotoProblem.off.message) }.lookRows()
            } else if !model.vault.policy.allows(.write, on: .homeAbilities) {
                Section { NoticeRow("Switch on Let it change things, in From your home, so that what you say can be kept with the photo.") }.lookRows()
            } else if let question = session.question {
                ask(question, session)
            } else if session.questions != nil {
                Section {
                    EmptyState(title: "That's all for now", systemImage: "photo", message: "Come back whenever you like. Inglenook never reminds you.")
                    Button("Show me a few more") { Task { await model.askAboutPhotos() } }.disabled(session.isAsking)
                }
                .lookRows()
            } else if session.isAsking {
                Section { NoticeRow("Asking your home.") }.lookRows()
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .pushedTitle("Remember this?")
        .lookPage()
        .task { if session.questions == nil, model.vault.policy.allows(.write, on: .homeAbilities) { await model.askAboutPhotos() } }
        .onChange(of: session.question?.id) { _, _ in text = "" }
        #if os(iOS)
        .onChange(of: text) { _, new in HandsFreeCall.shared.boxChanged(to: new) }
        .onDisappear { if HandsFreeCall.shared.dictating { Task { await HandsFreeCall.shared.end() } } }
        #endif
    }

    private func ask(_ question: HomeQuestion, _ session: HomePhotoSession) -> some View {
        Section {
            if let image = model.homeAbilitySession.image(question.photo.picture) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 360)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityElement()
                    .accessibilityLabel(HomePhotos.title(question.photo, calendar: .current))
                    .accessibilityAddTraits(.isImage)
            }
            Text(HomePhotoWords.ask(question)).font(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            if let day = question.photo.day { Text(HomePhotoWords.day(day, calendar: .current)).foregroundStyle(Brand.inkMuted) }
            TextField("Say or type it", text: $text, axis: .vertical)
                .lineLimit(1...4)
                .accessibilityLabel("Your answer")
                .accessibilityIdentifier("remember-answer")
            #if os(iOS)
            Button(HandsFreeCall.shared.dictating ? "Stop listening" : "Say it", systemImage: HandsFreeCall.shared.dictating ? "stop.fill" : "mic") {
                let words = $text
                Task {
                    if HandsFreeCall.shared.dictating { await HandsFreeCall.shared.end() } else { await HandsFreeCall.shared.dictate(after: words.wrappedValue) { words.wrappedValue = $0 } }
                }
            }
            #endif
            Button("Keep it with the photo") {
                let words = text
                Task { await model.answerPhoto(words) }
            }
            .disabled(session.isAsking || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("remember-keep")
            Button("Skip") { model.skipPhoto() }.disabled(session.isAsking)
            Button("Don't ask about this one") { Task { await model.dontAskAboutPhoto() } }.disabled(session.isAsking)
            Button("Don't bring them up") { Task { await model.rest(HomePhotoWords.whoRests(question, reply: ""), in: question) } }
                .disabled(session.isAsking)
                .accessibilityHint("Stops asking about whoever is in this, and leaves them out unless you look for them")
        } footer: {
            FooterText("Your words are saved with the photo at home, just as you said them, for both of you to see. Nothing is kept on this phone unless you tap to keep it.")
        }
        .lookRows()
    }
}
