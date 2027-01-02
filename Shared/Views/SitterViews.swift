import InglenookCore
import SwiftUI
#if os(macOS)
import AppKit
#endif

/// The sitter's sheet: a few lines for each child beside what their profile says, who to call, and the ways to hand it
/// over. Reached from People who visit, and from Home on a day a babysitter is coming.
struct SitterSheetView: View {
    @Environment(AppModel.self) private var model
    @State private var callName = ""
    @State private var callNumber = ""

    private var children: [FamilyProfile] { model.vault.profiles.people.filter { $0.stage == .child } }

    var body: some View {
        let sheet = model.vault.daysThatMatter.sitter
        let page = model.sitterPage
        Form {
            Section {
                Button("Show only this") { model.showSitter(page) }
                    .accessibilityHint("Fills the screen with the sheet. Leaving it needs your Face ID or passcode")
                    .accessibilityIdentifier("sitter-show")
                ShareLink(item: page.text) { Text("Share it") }
                Button("Print it") { SitterPrinter.run(page.text) }
            } footer: {
                FooterText("Leaving it locks Inglenook, and it goes when the \(AppModel.familyDeviceKind) locks too. Print or share it if they'll want it all evening.")
            }
            .lookRows()

            if children.isEmpty {
                Section {
                    EmptyState(title: "No children yet", systemImage: "figure.and.child.holdinghands",
                               message: "Mark someone as a child in Settings, People and invites, and their allergies, likes and food come here.")
                }
                .lookRows()
            }
            ForEach(children) { child in
                Section {
                    TextField(SitterPage.bedtime(of: child).map { "Bedtime, \($0) from their page" } ?? "Bedtime, such as 19:30, bath and two stories", text: bedtime(child.id), axis: .vertical)
                        .accessibilityLabel("Bedtime for \(child.name)")
                    TextField("Meals and snacks, such as tea at 17:00", text: meals(child.id), axis: .vertical)
                        .accessibilityLabel("Meals and snacks for \(child.name)")
                    NavigationLink { ProfileEditor(profileID: child.id) } label: { Text("Allergies, food, likes and dislikes") }
                } header: {
                    SectionHeader(child.name)
                }
                .lookRows()
            }

            Section {
                ForEach(sheet.calls) { call in
                    HStack {
                        ValueRow(call.name, value: call.number)
                        DangerButton("Remove") { model.update { $0.daysThatMatter.sitter.removeCall(call.id) } }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove \(call.name)")
                    }
                }
                if sheet.calls.count < SitterSheet.mostCalls {
                    TextField("Name", text: $callName)
                    TextField("Number", text: $callNumber)
                        #if os(iOS)
                        .keyboardType(.phonePad)
                        #endif
                        .accessibilityLabel("Their number")
                    Button("Add") { addCall() }
                        .disabled(SitterCall(name: callName, number: callNumber) == nil)
                }
            } header: {
                SectionHeader("Who to call")
            }
            .lookRows()

            Section {
                TextField("Anything else, such as the back door sticks", text: note, axis: .vertical)
                    .accessibilityLabel("Anything else")
            } footer: {
                FooterText("No AI sees it. Your own notes on a profile are never on the sheet.")
            }
            .lookRows()
        }
        // The phone pad has no return key, and covered what was under it.
        .numberPadDone()
        .scrollDismissesKeyboard(.immediately)
        .pushedTitle("Sitter's sheet")
        .lookPage()
    }

    private func bedtime(_ child: FamilyProfile.ID) -> Binding<String> {
        Binding(get: { model.vault.daysThatMatter.sitter.notes(for: child).bedtime }, set: { text in
            model.update { vault in
                var notes = vault.daysThatMatter.sitter.notes(for: child)
                notes.bedtime = text
                vault.daysThatMatter.sitter.set(notes, for: child)
            }
        })
    }

    private func meals(_ child: FamilyProfile.ID) -> Binding<String> {
        Binding(get: { model.vault.daysThatMatter.sitter.notes(for: child).meals }, set: { text in
            model.update { vault in
                var notes = vault.daysThatMatter.sitter.notes(for: child)
                notes.meals = text
                vault.daysThatMatter.sitter.set(notes, for: child)
            }
        })
    }

    private var note: Binding<String> {
        Binding(get: { model.vault.daysThatMatter.sitter.note }, set: { text in model.update { $0.daysThatMatter.sitter.setNote(text) } })
    }

    private func addCall() {
        guard let call = SitterCall(name: callName, number: callNumber) else { return }
        model.update { $0.daysThatMatter.sitter.add(call) }
        callName = ""
        callNumber = ""
    }
}

/// The whole screen while someone else holds the phone: the sheet, and one button, which locks Inglenook. It takes the
/// place of everything else in the window (`RootView`), so there is no tab, sheet or conversation behind it to reach.
struct SitterOnlyView: View {
    @Environment(AppModel.self) private var model
    let page: SitterPage
    @State private var finishing = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    ForEach(page.parts) { part in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(part.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                            ForEach(part.lines) { line in
                                if line.isWarning {
                                    NoticeRow("\(line.label): \(line.text)", kind: .warning)
                                } else {
                                    VStack(alignment: .leading, spacing: 0) {
                                        if !line.label.isEmpty { Text(line.label).font(.subheadline).foregroundStyle(Brand.inkMuted) }
                                        Text(line.text).font(.title3)
                                    }
                                    .accessibilityElement(children: .combine)
                                }
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: 640, alignment: .leading)
                .padding(20)
                .frame(maxWidth: .infinity)
            }
            Divider()
            // Ink, as the accent on a button's own grey is under 4.5 to 1.
            Button("Finished") { finishing = true }
                .foregroundStyle(Color.primary)
                .buttonStyle(.bordered)
                .controlSize(.large)
                .padding(12)
                .accessibilityHint("Locks Inglenook. Only its owner can open it")
                .accessibilityIdentifier("sitter-finished")
        }
        .background(Brand.page.ignoresSafeArea())
        // Asked once: a sitter can't bring the sheet back after a child's tap.
        .alert("Lock Inglenook?", isPresented: $finishing) {
            Button("Keep the sheet open", role: .cancel) {}
            Button("Lock") { model.endSitter() }
        } message: {
            Text("The sheet goes, and only the \(AppModel.familyDeviceKind)'s owner can open it again.")
        }
    }
}

/// Prints plain text through the system's own print sheet, on the person's tap.
@MainActor
enum SitterPrinter {
    static func run(_ text: String) {
        #if os(iOS)
        PlainPaper.print(text)
        #else
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 468, height: 648))
        view.string = text
        NSPrintOperation(view: view).run()
        #endif
    }
}

/// The way to the sheet, from People who visit.
struct SitterSheetLink: View {
    var body: some View {
        Section {
            NavigationLink { SitterSheetView() } label: { Text("Sitter's sheet") }
                .accessibilityIdentifier("sitter-sheet")
        } footer: {
            FooterText("Bedtime, meals, allergies, likes and who to call, to show, print or share.")
        }
        .lookRows()
    }
}
