import InglenookCore
import SwiftUI

/// Old screenshots, burst extras, near-duplicates and blurry shots, found on the device. The person picks
/// what goes; nothing is chosen for them. Laid out as in Photos: screenshots and blurry shots in a grid
/// with a tick on each, and each burst or set of near-duplicates as a row that opens a gallery to swipe
/// through and tick the photos to keep. Previews are read from this device as they come on screen.
/// What the scans found, and what was chosen, is held here only while the screen is open.
struct PhotoCleanupView: View {
    @Environment(AppModel.self) private var model
    @State private var findings: PhotoCleanupFindings?
    @State private var failure: String?
    /// The photos that go when the person taps Move. Never stored (rule 6).
    @State private var chosen: Set<String> = []
    @State private var moving = false
    @State private var result: String?
    @State private var looks: PhotoLibrarySource.LookScan?
    @State private var looksFailure: String?
    @State private var looked = (done: 0, total: 0)
    @State private var gallery: CleanupGalleryRequest?

    var body: some View {
        Form {
            if let failure {
                EmptyState(title: "Couldn't look through your photos", systemImage: "photo.on.rectangle", message: failure)
            } else if let findings {
                found(findings)
            } else {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Looking through your photos")
                }
            }
        }
        .navigationTitle("Clean up")
        .safeAreaInset(edge: .bottom) {
            if findings.map({ !$0.isEmpty }) == true || looks.map({ !$0.findings.isEmpty }) == true {
                moveBar
            }
        }
        #if os(iOS)
        .fullScreenCover(item: $gallery) { request in
            CleanupGallery(request: request, chosen: $chosen)
        }
        #else
        .sheet(item: $gallery) { request in
            CleanupGallery(request: request, chosen: $chosen)
        }
        #endif
        .task {
            await scan()
            await scanLooks()
        }
    }

    @ViewBuilder
    private func found(_ findings: PhotoCleanupFindings) -> some View {
        if findings.isEmpty, looks?.findings.isEmpty == true {
            EmptyState(title: "Nothing to clean up", systemImage: "checkmark.circle",
                       message: "No screenshots older than 30 days, extra burst shots, near-duplicates or blurry shots.")
        }

        if !findings.oldScreenshots.isEmpty {
            Section {
                grid(findings.oldScreenshots, title: "Old screenshots", isSet: false)
            } header: {
                header("Screenshots older than 30 days: \(findings.oldScreenshots.count)", ids: findings.oldScreenshots.map(\.id))
            }
        }

        if !findings.bursts.isEmpty {
            Section {
                ForEach(findings.bursts) { burst in
                    setRow(burstTitle(burst), kept: burst.kept, extras: burst.extras)
                }
            } header: {
                header("Extra shots in bursts: \(findings.burstExtras.count)", ids: findings.burstExtras.map(\.id))
            } footer: {
                FooterText("Select all, then untick the shots you want to keep. One from each burst always stays, and so do favourites.")
            }
        }

        lookSections()

        Section {
            if !canMove { Text("Set Photos to Read and write to move photos.") }
            Text(notes(findings)).font(.footnote).foregroundStyle(Color.primary)
        }

        if !findings.isEmpty || looks?.findings.isEmpty == false {
            PhotoShareSection(ids: chosen)
        }
    }

    @ViewBuilder
    private func lookSections() -> some View {
        if let looks {
            let found = looks.findings
            if !found.nearDuplicates.isEmpty {
                Section {
                    ForEach(found.nearDuplicates) { group in
                        setRow(similarTitle(group), kept: group.kept, extras: group.extras)
                    }
                } header: {
                    header("Near-duplicates: \(found.duplicateExtras.count)", ids: found.duplicateExtras.map(\.id))
                } footer: {
                    FooterText("Taken within 10 minutes and look the same.")
                }
            }
            if !found.blurry.isEmpty {
                Section {
                    grid(found.blurry, title: "Blurry shots", isSet: false)
                } header: {
                    header("Blurry shots: \(found.blurry.count)", ids: found.blurry.map(\.id))
                } footer: {
                    FooterText("At least one photo from each moment always stays.")
                }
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
                        Text("\(looked.done) of \(looked.total)")
                    }
                } else {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Looking for near-duplicates and blurry shots")
                    }
                }
            }
        }
    }

    // MARK: Pieces

    /// The section's title with Select all or Deselect all beside it, as in Photos.
    private func header(_ title: String, ids: [String]) -> some View {
        HStack {
            Text(title).foregroundStyle(Color.primary)
            Spacer()
            selectAll(ids)
                .font(.subheadline)
                .textCase(nil)
        }
    }

    private func selectAll(_ ids: [String]) -> some View {
        let all = !ids.isEmpty && Set(ids).isSubset(of: chosen)
        return Button(all ? "Deselect all" : "Select all") {
            if all { chosen.subtract(ids) } else { chosen.formUnion(ids) }
        }
        .buttonStyle(.borderless)
    }

    /// Photos in a grid, each with a badge that selects it. Tapping a photo opens the group larger.
    private func grid(_ photos: [PhotoFacts], title: String, isSet: Bool) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 3)], spacing: 3) {
            ForEach(photos) { photo in
                PhotoGridCell(
                    photo: photo,
                    selected: chosen.contains(photo.id),
                    canTick: isSet ? PhotoSetChoice.canTick(photo, in: chosen, set: photos) : PhotoSetChoice.canGo(photo),
                    tick: {
                        if isSet {
                            chosen = PhotoSetChoice.toggled(photo, in: chosen, set: photos)
                        } else if chosen.contains(photo.id) {
                            chosen.remove(photo.id)
                        } else {
                            chosen.insert(photo.id)
                        }
                    },
                    open: {
                        gallery = CleanupGalleryRequest(title: title, photos: photos, isSet: isSet, start: photo.id)
                    })
            }
        }
        .listRowInsets(EdgeInsets(top: 3, leading: 3, bottom: 3, trailing: 3))
    }

    /// A burst or a set of near-duplicates: a small heading, then all its photos in the grid. Select
    /// all ticks the extras, leaving the photo Photos or the rules would keep.
    @ViewBuilder
    private func setRow(_ title: String, kept: [PhotoFacts], extras: [PhotoFacts]) -> some View {
        let all = kept + extras
        HStack {
            Text(title).font(.subheadline.weight(.semibold))
            Spacer()
            Text(PhotoSetChoice.selectedLabel(chosen, of: all))
                .font(.subheadline)
                .foregroundStyle(Color.primary)
            selectAll(extras.filter(PhotoSetChoice.canGo).map(\.id))
                .font(.subheadline)
        }
        grid(all, title: title, isSet: true)
    }

    /// The Move button, always in reach at the bottom, as in Photos.
    private var moveBar: some View {
        VStack(spacing: 6) {
            if let result {
                Text(result).font(.footnote).multilineTextAlignment(.center)
            }
            Button(role: .destructive) {
                Task { await move() }
            } label: {
                Text(PhotoCleanupRules.moveLabel(chosen.count))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(chosen.isEmpty || moving || !canMove)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func similarTitle(_ group: SimilarShots) -> String {
        let date = (group.kept + group.extras).compactMap(\.created).min()
        let size = group.kept.count + group.extras.count
        return "\(size) similar" + (date.map { ", " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "")
    }

    private func burstTitle(_ burst: BurstExtras) -> String {
        let date = (burst.kept + burst.extras).compactMap(\.created).min()
        let size = burst.kept.count + burst.extras.count
        return "Burst of \(size)" + (date.map { ", " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "")
    }

    private var canMove: Bool { model.vault.policy.allows(.write, on: .photos) }

    private func notes(_ findings: PhotoCleanupFindings) -> String {
        var lines: [String] = []
        if let summary = looks?.summary.text { lines.append(summary) }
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

    /// Keeps only choices of photos still on the list, and never a favourite or hidden one.
    private func dropChoicesForGonePhotos() {
        let sets = (findings?.bursts ?? []).flatMap { $0.kept + $0.extras }
            + (looks?.findings.nearDuplicates ?? []).flatMap { $0.kept + $0.extras }
        var offered = Set((findings?.oldScreenshots ?? []).map(\.id) + sets.filter(PhotoSetChoice.canGo).map(\.id))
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
