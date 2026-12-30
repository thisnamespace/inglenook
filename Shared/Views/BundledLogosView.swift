import InglenookCore
import SwiftUI

/// Every logo this build came with, to spot one that is wrong or ugly, and whose are missing. Only in a Debug build:
///
///     -InglenookUITestMode -InglenookOpenSettings bundledlogos
///
/// shows the real ones. With "-InglenookSeedBundledLogos" too they are drawings, for the tests.
struct BundledLogosView: View {
    var body: some View {
        #if DEBUG
        BundledLogosList()
        #else
        EmptyView()
        #endif
    }
}

#if DEBUG
private struct BundledLogosList: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let ids = BundledLogoShelf.shared.ids
        let here = KnownPlaces.all.filter { ids.contains($0.id) }, missing = KnownPlaces.all.filter { !ids.contains($0.id) }
        List {
            if !here.isEmpty {
                // Each logo at the largest it is shown, and at the smallest.
                Section {
                    ForEach(here) { place in
                        HStack(spacing: 12) {
                            if let image = BundledLogoShelf.shared.image(for: place.id) {
                                LogoSquare(image: image, side: 44)
                                if !typeSize.isAccessibilitySize { LogoSquare(image: image, side: 32) }
                            }
                            words(place)
                        }
                        .accessibilityElement(children: .combine)
                    }
                } header: {
                    SectionHeader("In this build: \(here.count) of \(KnownPlaces.all.count)")
                } footer: {
                    FooterText("To leave one out, put its web address on a line of its own in Config/logos-leave-out.txt, run scripts/fetch-company-logos.py and build again. The logos belong to their companies.")
                }
                .lookRows()
            }
            Section {
                ForEach(missing) { words($0) }
            } header: {
                SectionHeader(missing.isEmpty ? "None missing" : "Without one: \(missing.count)")
            } footer: {
                FooterText(here.isEmpty ? "This build came with no logos. Run scripts/fetch-company-logos.py on the Mac and build again." : "Each of these keeps its symbol or first letters.")
            }
            .lookRows()
        }
        .pushedTitle("Logos in this build")
        .lookPage()
    }

    private func words(_ place: KnownPlace) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(place.name)
            Text(place.id).font(.footnote).foregroundStyle(Brand.inkMuted).textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
#endif
