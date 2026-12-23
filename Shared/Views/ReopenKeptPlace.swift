import SwiftUI

/// After a lock, opens Clean up again on the tab it was on, with your place put back.
private struct ReopensKeptPlace: ViewModifier {
    @Environment(AppModel.self) private var model
    let tab: AppTab

    func body(content: Content) -> some View {
        content.navigationDestination(isPresented: Binding(
            get: { model.reopenCleanUp && model.selectedTab == tab },
            set: { if !$0 { model.reopenCleanUp = false } })) {
            PhotoCleanupView(resuming: true)
        }
    }
}

extension View {
    /// Opens Clean up again after a lock when this tab was in front.
    func reopensKeptPlace(_ tab: AppTab) -> some View {
        modifier(ReopensKeptPlace(tab: tab))
    }
}
