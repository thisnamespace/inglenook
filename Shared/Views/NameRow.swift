import SwiftUI

/// The name on the page for changing someone, as a row like the ones under it: what it is, then the name, which is changed
/// where it stands (Michael, 31 Dec 2026). The page's title says what the page is for, so the name is there once.
struct NameRow: View {
    static let pageTitle: LocalizedStringKey = "Edit details"

    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var name: String
    /// On Return. The page writes it as it goes too.
    let save: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        let isLarge = typeSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 16))
        layout {
            Text("Name")
                .foregroundStyle(Color.primary)
                .accessibilityHidden(true)
            // Upright, so a long name wraps instead of being cut.
            TextField("Name", text: $name, axis: .vertical)
                .labelsHidden()
                .foregroundStyle(Brand.inkMuted)
                .multilineTextAlignment(isLarge ? .leading : .trailing)
                .frame(maxWidth: .infinity, alignment: isLarge ? .leading : .trailing)
                .focused($focused)
                .onSubmit(save)
                .onChange(of: name) { old, new in oneLine(old, new) }
                .accessibilityLabel("Name")
                .accessibilityIdentifier("edit-name")
        }
    }

    /// A field that wraps takes Return as a new line. Here it means done, and a name pasted over two lines goes on one.
    private func oneLine(_ old: String, _ new: String) {
        guard new.contains(where: { $0.isNewline }) else { return }
        guard new.count == old.count + 1 else {
            name = new.split(whereSeparator: { $0.isNewline }).joined(separator: " ")
            return
        }
        name = new.filter { !$0.isNewline }
        save()
        focused = false
    }
}
