import InglenookCore
import SwiftUI

// The tour, the list of everything Inglenook can do, and what each feature is as it is first opened (agreed 1 Jan 2027).
// The words are `ShowAround.swift`, in InglenookCore.

// MARK: The tour

/// Over the tabs, one stop at a time, each on its own tab. It can be left at any point.
struct TourCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var isRead: Bool
    @Binding var stop: TourStop?
    let show: (MainPlace) -> Void

    var body: some View {
        if let now = stop {
            VStack(alignment: .leading, spacing: 12) {
                ViewThatFits(in: .vertical) {
                    words(now)
                    ScrollView { words(now) }
                }
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 20))
                layout {
                    Button(now.next == nil ? "Done" : "Next") { go(now.next) }
                        .fontWeight(.semibold)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("tour-next")
                    if let before = now.before {
                        Button("Back") { go(before) }.frame(minWidth: 44, minHeight: 44).accessibilityIdentifier("tour-back")
                    }
                    if now.next != nil {
                        Button("Stop") { go(nil) }.frame(minWidth: 44, minHeight: 44).accessibilityHint("Ends the tour").accessibilityIdentifier("tour-stop")
                    }
                }
                .foregroundStyle(Brand.tileInk)
                .buttonStyle(.plain)
            }
            .padding(20)
            .frame(maxWidth: 480, alignment: .leading)
            .background(Surface.card, in: .rect(cornerRadius: 24))
            .shadow(color: .black.opacity(0.25), radius: 20, y: 6)
            .padding(.horizontal, 16)
            // Clear of the tabs and the bar above them, which it talks about.
            .padding(.bottom, 148)
            .padding(.top, 60)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("tour")
            .onChange(of: now, initial: true) {
                show(now.tab)
                isRead = true
            }
        }
    }

    private func go(_ next: TourStop?) { withAnimation { stop = next } }

    private func words(_ now: TourStop) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(now.count).font(.footnote).foregroundStyle(Brand.inkMuted)
            Text(now.title).font(.title2.weight(.semibold)).foregroundStyle(Color.primary).accessibilityAddTraits(.isHeader)
            Text(now.line).foregroundStyle(Color.primary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityFocused($isRead)
    }
}

// MARK: Everything Inglenook can do

/// Settings, Help: each feature by where it is, with what it does.
struct EverythingView: View {
    static let title = "Everything Inglenook can do"
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            ForEach(PlaceGroup.allCases) { group in
                let places = group.places.filter { $0.isOffered(by: model) }
                if !places.isEmpty {
                    Section {
                        ForEach(places) { place in
                            NavigationLink { PlaceExplainedView(place: place) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(place.title).foregroundStyle(Color.primary)
                                    Text(place.line).font(.footnote).foregroundStyle(Brand.inkMuted)
                                }
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityElement(children: .combine)
                            }
                            .accessibilityIdentifier("everything-\(place.rawValue)")
                        }
                    } header: {
                        SectionHeader("\(group.tab.title), \(group.title)")
                    }
                    .lookRows()
                }
            }
        }
        .pushedTitle(Self.title)
        .lookPage()
    }
}

/// One feature, from the list: what it is, and the way to it.
private struct PlaceExplainedView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openTab) private var openTab
    @State private var guide: SetupGuide?
    let place: FeaturePlace

    var body: some View {
        Form {
            PlaceExplainedSections(place: place, saysWhere: true)
            Section {
                MainButton("Show me") { openTab(place) }.accessibilityIdentifier("explained-show")
                if let one = model.guide(for: place) {
                    Button("Set it up with me") { guide = one }.frame(maxWidth: .infinity).accessibilityIdentifier("explained-set-up")
                }
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .lookRows()
        }
        .pushedTitle(place.title)
        .lookPage()
        .setupGuide($guide)
    }
}

private struct PlaceExplainedSections: View {
    let place: FeaturePlace
    let saysWhere: Bool

    var body: some View {
        Section {
            Text(place.line).font(.title3).fixedSize(horizontal: false, vertical: true)
            if saysWhere { ValueRow("Where it is", value: place.whereItIs) }
        }
        .lookRows()
        Section {
            ForEach(Array(place.steps.enumerated()), id: \.offset) { index, step in
                Label { Text(step).fixedSize(horizontal: false, vertical: true) } icon: {
                    Image(systemName: "\(index + 1).circle").foregroundStyle(Brand.tileInk).accessibilityHidden(true)
                }
            }
        } header: {
            SectionHeader("How it works")
        }
        .lookRows()
        Section { Text(place.uses).fixedSize(horizontal: false, vertical: true) } header: { SectionHeader("What it uses, and who sees it") }.lookRows()
    }
}

extension AppModel {
    /// The guide for a feature, where this person may use it. None while health numbers are out of sight.
    func guide(for place: FeaturePlace) -> SetupGuide? {
        place == .healthPlan && numbersHidden ? nil : place.guide(for: planPerson?.id)
    }

    /// One that is set up already needs no explaining.
    fileprivate func explains(_ place: FeaturePlace) -> Bool {
        if place == .workouts && vault.workouts.isOn || place == .healthPlan && vault.healthPlan.isOn { return false }
        return state == .unlocked && vault.app.explains(place)
    }
}

// MARK: The first time

/// Over a feature's page the first time it is opened, and never again.
private struct ExplainsItself: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var isExplaining = false
    @State private var guide: SetupGuide?
    /// Opens once the explanation is away: one sheet can't open as another closes.
    @State private var opensGuide = false
    let place: FeaturePlace

    func body(content: Content) -> some View {
        content
            .onAppear { if model.explains(place) { isExplaining = true } }
            .background {
                Color.clear.sheet(isPresented: $isExplaining, onDismiss: seen) { FirstTimeSheet(place: place) { opensGuide = true }.talksInFront() }
            }
            .setupGuide($guide)
    }

    private func seen() {
        // Inglenook locking puts it away too, which isn't having seen it.
        guard model.state == .unlocked else { return }
        model.update { $0.app.explained.insert(place.rawValue) }
        if opensGuide {
            opensGuide = false
            guide = model.guide(for: place)
        }
    }
}

private struct FirstTimeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let place: FeaturePlace
    let setUp: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                PlaceExplainedSections(place: place, saysWhere: false)
                Section {
                    if model.guide(for: place) != nil {
                        MainButton("Set it up with me") {
                            setUp()
                            dismiss()
                        }
                        .accessibilityIdentifier("first-set-up")
                        Button("Look around") { dismiss() }.frame(maxWidth: .infinity).accessibilityIdentifier("first-look")
                    } else {
                        MainButton("Look around") { dismiss() }.accessibilityIdentifier("first-look")
                    }
                } footer: {
                    FooterText("This comes once for each part. It is always in Settings, Help, \(EverythingView.title).")
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .lookRows()
            }
            .lookPage()
            .navigationTitle(place.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .solidHeader()
            .wayOut(.close)
        }
        .presentationSizing(.page)
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
    }
}

extension View {
    /// Says what the feature is the first time its page is opened.
    func explainsItself(_ place: FeaturePlace) -> some View { modifier(ExplainsItself(place: place)) }
}

/// Settings, Help: the tour, everything there is, and the explanations again.
struct ShowAroundHelpSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.startTour) private var startTour

    var body: some View {
        Section {
            Button("Show me around") { startTour() }.accessibilityIdentifier("help-tour")
            NavigationLink(EverythingView.title) { EverythingView() }.accessibilityIdentifier("help-everything")
            if !model.vault.app.explained.isEmpty {
                Button("Explain each part again") { model.update { $0.app.explained = [] } }
                    .accessibilityHint("Each part says what it is the next time you open it")
            }
        } footer: {
            FooterText("The tour is six short stops. Each part also says what it is the first time you open it.")
        }
        .lookRows()
    }
}
