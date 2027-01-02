import InglenookCore
import SwiftUI

/// Under a line that says where to go in Settings: the page itself, one tap away, over whatever is in front, so what was
/// being done is still there on the way back (`WayThere`). Nothing for any other line.
struct WayThereButton: View {
    @Environment(AppModel.self) private var model: AppModel?
    @Environment(\.isOnSettingsPage) private var isOnSettingsPage
    private let way: WayThere?
    @State private var opened: WayThere?

    init(_ words: String) { way = WayThere.named(in: words) }

    var body: some View {
        if let way, let model, !isOnSettingsPage {
            Button(way.title) { opened = way }
                .buttonStyle(.borderless)
                .frame(minHeight: 44)
                .accessibilityIdentifier("way-there")
                .background {
                    Color.clear.sheet(item: $opened) { way in
                        NavigationStack {
                            page(way).wayOut(.close)
                        }
                        .environment(\.isOnSettingsPage, true)
                        .environment(model)
                        .talksInFront()
                        #if os(macOS)
                        .frame(minWidth: 480, minHeight: 560)
                        #endif
                    }
                }
        }
    }

    @ViewBuilder private func page(_ way: WayThere) -> some View {
        switch way {
        case .source(let id): ConnectorView(manifest: ConnectorManifest.manifest(for: id))
        case .place(let place): place.page
        }
    }
}

extension EnvironmentValues {
    /// True on a page of Settings, where a line that names one needs no way to it.
    @Entry var isOnSettingsPage = false
}
