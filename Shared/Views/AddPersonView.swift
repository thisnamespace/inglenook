import InglenookCore
import SwiftUI

/// Someone new, behind the plus on People and Add in Family: their name and whether they are an adult or a child,
/// together, or a sentence for AI to draft them from.
struct AddPersonView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        Form {
            Section {
                AddPersonRows("Name", name: $name, asksAtOnce: true, add: add)
            }
            .lookRows()
            AskToBuildSection(build: .person(named: nil))
        }
        .pushedTitle("Add someone")
        .wayOut(.page(hasChanges: !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
        .lookPage()
    }

    private func add(_ name: String, _ stage: FamilyProfile.Stage) throws {
        var book = model.vault.profiles
        try book.addProfile(named: name, stage: stage)
        model.update { $0.profiles = book }
        dismiss()
    }
}

/// A name, then Adult or Child, which adds them. So nobody is added without it being said which they are.
struct AddPersonRows: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let prompt: String
    @Binding var name: String
    /// Adult and Child show before anything is typed. Where adding someone is only one of the choices, they wait.
    let asksAtOnce: Bool
    let add: (String, FamilyProfile.Stage) throws -> Void
    @State private var problem: String?
    @FocusState private var typing: Bool

    init(_ prompt: String, name: Binding<String>, asksAtOnce: Bool, add: @escaping (String, FamilyProfile.Stage) throws -> Void) {
        self.prompt = prompt
        _name = name
        self.asksAtOnce = asksAtOnce
        self.add = add
    }

    private var typed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        // Upright, so a long name wraps at large text instead of being cut off.
        TextField(prompt, text: $name, axis: .vertical)
            .accessibilityLabel(prompt)
            .focused($typing)
            // It takes Return as a new line, so one typed at the end puts the keyboard away instead.
            .onChange(of: name) { _, new in
                guard new.last?.isNewline == true else { return }
                name = String(new.dropLast())
                typing = false
            }
        if asksAtOnce || !typed.isEmpty {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                Text("Add them as")
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(FamilyProfile.Stage.allCases, id: \.self) { stage in
                    // Bordered, so each is a button of its own in the row, and never squeezed by the words.
                    Button(stage.label) { addNow(stage) }
                        .buttonStyle(.bordered)
                        .fixedSize()
                        .accessibilityLabel(stage == .adult ? "Add as an adult" : "Add as a child")
                        .accessibilityIdentifier("add-person-\(stage.rawValue)")
                }
            }
        }
        if let problem { NoticeRow(problem, kind: .problem) }
    }

    private func addNow(_ stage: FamilyProfile.Stage) {
        guard !typed.isEmpty else {
            problem = "Type their name first."
            typing = true
            return
        }
        typing = false
        do {
            try add(typed, stage)
            name = ""
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }
}
