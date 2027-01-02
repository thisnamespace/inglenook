import InglenookCore
import SwiftUI

// A small card on Home that wants one thing (Michael, 31 Dec 2026): what it is about, a line or two, and one button.
// Anything else there is to do about it is in the menu a touch and hold opens, which VoiceOver has as actions, and on
// the page a tap on its words opens.

/// A line under a card's name.
struct HomeNoteLine: Identifiable {
    let words: String
    /// Something not to miss, such as an allergy.
    var warns = false
    var id: String { words }
}

/// Something else that can be done about a card, in its menu.
struct HomeNoteChoice: Identifiable {
    let title: String
    let systemImage: String
    let act: () -> Void
    var id: String { title }
    /// A no, or not now. It is on the card too, as a cross, so nobody has to know about the menu to be rid of it.
    var isNo: Bool { systemImage == "xmark" || systemImage == "clock" }

    init(_ title: String, _ systemImage: String, act: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.act = act
    }
}

struct HomeNoteCard<Action: View>: View {
    let card: HomeCard?
    let title: String
    let lines: [HomeNoteLine]
    /// Named on the button that opens it, for VoiceOver and the UI tests.
    let identifier: String
    /// Opens the whole of it. Nil when there is nothing more to see.
    let open: (() -> Void)?
    let also: [HomeNoteChoice]
    /// The one button, or nothing where a tap on the words is all there is.
    let action: Action

    init(_ card: HomeCard?, title: String, lines: [HomeNoteLine] = [], identifier: String = "home-note", open: (() -> Void)? = nil,
         also: [HomeNoteChoice] = [], @ViewBuilder action: () -> Action) {
        self.card = card
        self.title = title
        self.lines = lines
        self.identifier = identifier
        self.open = open
        self.also = also
        self.action = action()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 4) {
                if let open {
                    Button(action: open) { words(opens: true) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens it")
                        .accessibilityIdentifier(identifier)
                } else {
                    words(opens: false).accessibilityElement(children: .combine).accessibilityIdentifier(identifier)
                }
                if let no = also.first(where: \.isNo) { cross(no) }
            }
            action.buttonStyle(.bordered).controlSize(.large).multilineTextAlignment(.leading)
        }
        .homeCard(padding: 14)
        .homeMenu(card, also: also)
    }

    /// Its own words for VoiceOver: "Not now", "Skip".
    private func cross(_ no: HomeNoteChoice) -> some View {
        Button(action: no.act) {
            Image(systemName: "xmark")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Brand.inkMuted)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The symbol lines up with the card's edge, and what can be tapped goes past it.
        .padding(.top, -10)
        .padding(.trailing, -14)
        .accessibilityLabel(no.title)
        .accessibilityIdentifier("home-note-no")
    }

    private func words(opens: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.semibold).foregroundStyle(Color.primary)
                ForEach(lines) { line in
                    if line.warns {
                        Label(line.words, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(Brand.emberInk)
                    } else {
                        Text(line.words).font(.subheadline).foregroundStyle(Brand.inkMuted)
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if opens {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Brand.inkMuted).accessibilityHidden(true)
            }
        }
        .frame(minHeight: opens ? 44 : 0)
        .contentShape(Rectangle())
    }
}

extension HomeNoteCard where Action == EmptyView {
    /// One that is only opened.
    init(_ card: HomeCard?, title: String, lines: [HomeNoteLine] = [], identifier: String = "home-note", open: (() -> Void)? = nil,
         also: [HomeNoteChoice] = []) {
        self.init(card, title: title, lines: lines, identifier: identifier, open: open, also: also) { EmptyView() }
    }
}

/// The one button of a card that asks something with more than two answers: the answers are in its menu.
struct HomeAnswers<Answers: View>: View {
    let title: String
    let identifier: String
    @ViewBuilder let answers: Answers

    var body: some View {
        Menu { answers } label: { Text(title) }
            .accessibilityIdentifier(identifier)
    }
}

/// A page opened from a card's words or its menu, over Home with the way back to it.
enum HomePage: Hashable {
    case visit(Visit.ID), house, aims, packing, sitter, matters
    /// Something that matters most, over Home with the way back to it.
    case place(FeaturePlace)
    case pastConversations, outside
    case gifts(GiftPerson.ID), questions(QuestionFor), lookBack(FamilyProfile.ID)

    @MainActor @ViewBuilder var destination: some View {
        switch self {
        case .visit(let id): VisitReadyView(visitID: id)
        case .matters: WhatMattersView()
        case .pastConversations: PastConversationsView()
        case .outside: OutsidePlacesView()
        case .place(let place): place.page
        case .house: HouseView()
        case .aims: AimsView()
        case .packing: PackingPage()
        case .sitter: SitterSheetView()
        case .gifts(let id): GiftPersonView(personID: id)
        case .questions(let who): QuestionsView(who: who)
        case .lookBack(let id): LookBackView(childID: id)
        }
    }
}
