import InglenookCore
import SwiftUI

/// Old screenshots, burst extras, near-duplicates and blurry shots, found on the device. The person picks
/// what goes; nothing is chosen for them. Each row shows the photos it is about, read from this device as
/// the row comes on screen. Tapping a photo shows it larger, with the choice to keep it, which takes it
/// off the list. What the scans found, and what was kept, is held here only while the screen is open.
struct PhotoCleanupView: View {
    @Environment(AppModel.self) private var model
    @State private var findings: PhotoCleanupFindings?
    @State private var failure: String?
    @State private var chosen: Set<String> = []
    @State private var moving = false
    @State private var result: String?
    @State private var looks: PhotoLibrarySource.LookScan?
    @State private var looksFailure: String?
    @State private var looked = (done: 0, total: 0)
    /// Photos the person looked at and chose to keep. Never stored (rule 6), so another visit may
    /// offer them again.
    @State private var kept: Set<String> = []
    @State private var looking: PhotoTile?

    var body: some View {
        Form {
            if let failure {
                EmptyState(title: "Couldn't look through your photos", systemImage: "photo.on.rectangle", message: failure)
            } else if let findings {
                found(findings.keeping(kept))
            } else {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Looking through your photos")
                }
            }
        }
        .navigationTitle("Clean up")
        .sheet(item: $looking) { photo in
            CleanupPhotoSheet(photo: photo, standing: standing(photo.id)) {
                kept.insert(photo.id)
                chosen.remove(photo.id)
            } putBack: {
                kept.remove(photo.id)
            }
        }
        .task {
            await scan()
            await scanLooks()
        }
    }

    @ViewBuilder
    private func found(_ findings: PhotoCleanupFindings) -> some View {
        if findings.isEmpty, shownLooks?.isEmpty == true {
            if kept.isEmpty {
                EmptyState(title: "Nothing to clean up", systemImage: "checkmark.circle",
                           message: "No screenshots older than 30 days, extra burst shots, near-duplicates or blurry shots.")
            } else {
                EmptyState(title: "Nothing left to clean up", systemImage: "checkmark.circle",
                           message: "You kept everything Inglenook found.")
            }
        }

        if !findings.oldScreenshots.isEmpty {
            Section {
                selectAll(findings.oldScreenshots.map(\.id))
                ForEach(findings.oldScreenshots) { photo in
                    photoRow(photo, photo.created.map { "Screenshot, " + $0.formatted(date: .abbreviated, time: .omitted) } ?? "Screenshot")
                }
            } header: {
                Text("Screenshots older than 30 days: \(findings.oldScreenshots.count)").foregroundStyle(Color.primary)
            }
        }

        if !findings.bursts.isEmpty {
            Section {
                selectAll(findings.burstExtras.map(\.id))
                ForEach(findings.bursts) { burst in
                    setRow(burstTitle(burst), kept: burst.kept, extras: burst.extras)
                }
            } header: {
                Text("Extra shots in bursts: \(findings.burstExtras.count)").foregroundStyle(Color.primary)
            } footer: {
                FooterText("Each burst keeps the photo you picked in Photos, or else its favourite or edited one. Favourites and hidden photos are never offered. Tap a photo to see it larger and keep it.")
            }
        }

        lookSections()

        if !kept.isEmpty {
            Section {
                Text("You kept \(kept.count) \(kept.count == 1 ? "photo" : "photos"), so \(kept.count == 1 ? "it is" : "they are") off the list.")
                Button(kept.count == 1 ? "Put it back in the list" : "Put them back in the list") { kept = [] }
            } footer: {
                FooterText("Inglenook doesn't remember what you kept, so another visit to Clean up may offer \(kept.count == 1 ? "it" : "them") again. A favourite is never offered.")
            }
        }

        Section {
            Button(PhotoCleanupRules.moveLabel(chosen.count), role: .destructive) {
                Task { await move() }
            }
            .disabled(chosen.isEmpty || moving || !canMove)
            if let result { Text(result) }
        } footer: {
            FooterText(footerText(findings))
        }

        if !findings.isEmpty || shownLooks?.isEmpty == false {
            PhotoShareSection(ids: chosen)
        }
    }

    @ViewBuilder
    private func lookSections() -> some View {
        if let looks {
            let found = looks.findings.keeping(kept)
            if !found.nearDuplicates.isEmpty {
                Section {
                    selectAll(found.duplicateExtras.map(\.id))
                    ForEach(found.nearDuplicates) { group in
                        setRow(similarTitle(group), kept: group.kept, extras: group.extras)
                    }
                } header: {
                    Text("Near-duplicates: \(found.duplicateExtras.count)").foregroundStyle(Color.primary)
                } footer: {
                    FooterText("Photos taken within 10 minutes of each other that look the same. Each set keeps a favourite or edited photo, or else the sharpest.")
                }
            }
            if !found.blurry.isEmpty {
                Section {
                    selectAll(found.blurry.map(\.id))
                    ForEach(found.blurry) { photo in
                        photoRow(photo, photo.created.map { "Blurry photo, " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "Blurry photo")
                    }
                } header: {
                    Text("Blurry shots: \(found.blurry.count)").foregroundStyle(Color.primary)
                } footer: {
                    FooterText("Inglenook keeps at least one photo from each moment, even when they are all blurred.")
                }
            }
            Section {
                Text(looks.summary.text)
            }
        } else if let looksFailure {
            Section {
                Text("Couldn't look for near-duplicates and blurry shots. \(looksFailure)")
            }
        } else {
            Section {
                if looked.total > 0 {
                    ProgressView(value: Double(looked.done), total: Double(looked.total)) {
                        Text("Looking for near-duplicates and blurry shots")
                    } currentValueLabel: {
                        Text("\(looked.done) of \(looked.total) photos taken close together")
                    }
                } else {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Looking for near-duplicates and blurry shots")
                    }
                }
            } footer: {
                FooterText("This runs while Clean up is open, on this device.")
            }
        }
    }

    /// One photo that can go: the photo, which opens a larger look, then the switch that chooses it.
    private func photoRow(_ photo: PhotoFacts, _ text: String) -> some View {
        HStack(spacing: 12) {
            Button {
                looking = PhotoTile(id: photo.id, created: photo.created)
            } label: {
                PhotoThumbnail(id: photo.id, side: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(PhotoTileStrip.lookLabel(photo.created))
            Toggle(isOn: binding(for: [photo.id])) { Text(text) }
        }
    }

    /// A burst or a set of near-duplicates: the switch that chooses its extras, the photos it keeps,
    /// then the extras. Each photo opens a larger look.
    private func setRow(_ title: String, kept: [PhotoFacts], extras: [PhotoFacts]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: binding(for: extras.map(\.id))) { Text(title) }
            Text("Keeps \(kept.count)").font(.footnote)
            PhotoTileStrip(tiles: PhotoCleanupRules.tiles(kept)) { looking = $0 }
            Text("\(extras.count) extra").font(.footnote)
            PhotoTileStrip(tiles: PhotoCleanupRules.tiles(extras)) { looking = $0 }
        }
    }

    /// The near-duplicates and blurry shots still on the list, once the scan has finished.
    private var shownLooks: PhotoLookFindings? { looks?.findings.keeping(kept) }

    /// Whether a photo can go, was kept by the person on this visit, or is one the rules keep.
    private func standing(_ id: String) -> CleanupPhotoSheet.Standing {
        if kept.contains(id) { return .keptByYou }
        let shown = findings?.keeping(kept)
        var offered = Set((shown?.oldScreenshots ?? []).map(\.id) + (shown?.burstExtras ?? []).map(\.id))
        offered.formUnion(shownLooks?.offeredIDs ?? [])
        return offered.contains(id) ? .offered : .keptByRules
    }

    private func similarTitle(_ group: SimilarShots) -> String {
        let date = (group.kept + group.extras).compactMap(\.created).min()
        let size = group.kept.count + group.extras.count
        return "\(size) similar photos" + (date.map { ", " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "")
    }

    private func selectAll(_ ids: [String]) -> some View {
        let all = Set(ids).isSubset(of: chosen)
        return Button(all ? "Choose none" : "Choose all") {
            if all { chosen.subtract(ids) } else { chosen.formUnion(ids) }
        }
    }

    private func binding(for ids: [String]) -> Binding<Bool> {
        Binding(
            get: { Set(ids).isSubset(of: chosen) },
            set: { on in if on { chosen.formUnion(ids) } else { chosen.subtract(ids) } })
    }

    private func burstTitle(_ burst: BurstExtras) -> String {
        let date = (burst.kept + burst.extras).compactMap(\.created).min()
        let size = burst.kept.count + burst.extras.count
        return "Burst of \(size)" + (date.map { ", " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "")
    }

    private var canMove: Bool { model.vault.policy.allows(.write, on: .photos) }

    private func footerText(_ findings: PhotoCleanupFindings) -> String {
        var lines: [String] = []
        if !canMove { lines.append("Set Photos to Read and write to move photos.") }
        lines.append("Photos asks before anything moves. You can get them back from Recently Deleted in Photos.")
        if findings.skippedInICloud + (looks?.skippedInICloud ?? 0) > 0 {
            let count = findings.skippedInICloud + (looks?.skippedInICloud ?? 0)
            lines.append("\(count) \(count == 1 ? "photo is" : "photos are") only in iCloud, so Inglenook left \(count == 1 ? "it" : "them") out.")
        }
        if model.photos.access == .limited {
            lines.append("Inglenook can see only the photos you chose for it. You can change this in the Settings app, under Privacy, Photos.")
        }
        return lines.joined(separator: " ")
    }

    private func scan() async {
        do {
            findings = try await model.photos.scan()
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
        dropChoicesForGonePhotos()
    }

    /// Near-duplicates and blur. Run once per visit: after a move, photos that are gone are dropped
    /// rather than scanning again.
    private func scanLooks() async {
        do {
            looks = try await model.photos.scanLooks { done, total in
                Task { @MainActor in looked = (done, total) }
            }
            looksFailure = nil
        } catch is CancellationError {
            return
        } catch {
            looksFailure = error.localizedDescription
        }
    }

    private func dropChoicesForGonePhotos() {
        var offered = Set((findings?.oldScreenshots ?? []).map(\.id) + (findings?.burstExtras ?? []).map(\.id))
        offered.formUnion(looks?.findings.offeredIDs ?? [])
        chosen.formIntersection(offered)
    }

    private func move() async {
        moving = true
        let asked = Array(chosen)
        result = await model.movePhotosToRecentlyDeleted(asked)
        moving = false
        if let current = looks {
            let gone = Set(asked).subtracting(model.photos.existing(asked))
            looks?.findings = current.findings.removing(gone)
        }
        await scan()
    }
}

/// One photo from Clean up, larger, read from this device only. A photo on the list can be kept, which
/// takes it off the list; one the person kept can go back on it.
private struct CleanupPhotoSheet: View {
    enum Standing {
        case offered
        case keptByYou
        case keptByRules
    }

    @Environment(\.dismiss) private var dismiss
    let photo: PhotoTile
    let standing: Standing
    let keep: () -> Void
    let putBack: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PhotoThumbnail(id: photo.id, side: 1024, fill: false)
                        .frame(maxWidth: .infinity)
                    ValueRow("Taken", value: photo.created.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "No date")
                }
                Section {
                    switch standing {
                    case .offered:
                        Button("Keep this photo") {
                            keep()
                            dismiss()
                        }
                    case .keptByYou:
                        Button("Put it back in the list") {
                            putBack()
                            dismiss()
                        }
                    case .keptByRules:
                        Text("Inglenook keeps this one.")
                    }
                } footer: {
                    FooterText(footer)
                }
            }
            .navigationTitle("Photo")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 480)
        #endif
    }

    private var footer: String {
        switch standing {
        case .offered:
            "Keeping takes this photo off the list, so nothing here can move it. Inglenook doesn't remember the choice, and another visit to Clean up may offer it again."
        case .keptByYou:
            "You kept this photo, so it is off the list."
        case .keptByRules:
            "Each burst or set of similar photos keeps at least one, and this is one of them, so it is never on the list."
        }
    }
}
