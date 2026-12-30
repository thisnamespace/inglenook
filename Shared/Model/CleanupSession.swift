import Foundation
import InglenookCore
import Observation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// What Clean up is doing: its scans, what they found, what is ticked and the gallery open. Held here
/// rather than in the screen, so locking doesn't lose it (Michael's decision, 23 Dec 2026).
///
/// - As Inglenook locks, `packForLock` hands back the place to keep in the vault (photo ids only) and
///   clears everything readable here. A look scan still running carries on; its result is sealed to
///   a key whose private half went into the vault, and the plain copy dropped.
/// - After Face ID, `restore` puts the place back, reading each photo's facts from the library again.
/// - The look scan goes on while the phone is locked, as everything does that `AwayWork` runs, with a count on
///   the Lock Screen, where it can be cancelled.
@MainActor
@Observable
final class CleanupSession {
    private(set) var findings: PhotoCleanupFindings?
    var failure: String?
    /// The photos that go when the person taps Move. In memory while unlocked, and in the vault's
    /// kept place while locked, never elsewhere (rule 6).
    var chosen: Set<String> = []
    var moving = false
    var result: String?
    var looks: PhotoLibrarySource.LookScan?
    private(set) var looksFailure: String?
    private(set) var looked = (done: 0, total: 0)
    var gallery: CleanupGalleryRequest?
    /// The photo on screen in the gallery.
    var galleryCurrent: String?

    /// The visit to Clean up these belong to. A new visit starts afresh; coming back to the same one,
    /// or to the screen reopened after a lock, carries on.
    private var visit: UUID?
    /// True while the Clean up screen is on screen, so a lock knows to keep its place.
    private var onScreen = false
    private var lookTask: Task<Void, Never>?
    /// Bumped by each new look scan and by clearing, so a scan stopped or forgotten can't bring its
    /// result back afterwards, while locked least of all.
    private var lookRun = 0
    /// Set while locked: a look scan that finishes seals its result to this, and drops the plain copy.
    private var sealTo: Curve25519.KeyAgreement.PublicKey?
    private var sealedLooks: Data?

    private let photos: PhotoLibrarySource

    private let away: AwayWork

    init(photos: PhotoLibrarySource, away: AwayWork) {
        self.photos = photos
        self.away = away
    }

    var isLooking: Bool { lookTask != nil }

    // MARK: The screen

    /// The screen appeared. `resuming` is true for the screen Inglenook reopens after a lock.
    func appeared(visit id: UUID, resuming: Bool) async {
        onScreen = true
        if visit != id {
            if !resuming { clear() }
            visit = id
        }
        await scan()
        if looks == nil, looksFailure == nil, lookTask == nil { startLooks() }
    }

    /// The screen went. While unlocked that is the person leaving, or another tab: the look scan
    /// stops as it always has, and starts again if they come back. A lock is handled by `packForLock`.
    func disappeared(unlocked: Bool) {
        guard unlocked else { return }
        onScreen = false
        lookTask?.cancel()
    }

    // MARK: Scans

    func scan() async {
        do {
            findings = try await photos.scan()
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
        dropChoicesForGonePhotos()
    }

    /// Near-duplicates and blur. Run once per visit: after a move, photos that are gone are dropped
    /// rather than scanning again.
    private func startLooks() {
        lookRun += 1
        let run = lookRun
        lookTask = Task {
            let row = AwayResult(kind: .photos, name: "", sources: [.photos])
            // Plain code on this device, so it waits behind nothing.
            _ = await away.begin(row) { self.lookTask?.cancel() }
            var outcome: Result<PhotoLibrarySource.LookScan, Error>
            do {
                let scan = try await photos.scanLooks { done, total in
                    Task { @MainActor in
                        self.looked = (done, total)
                        self.away.report(row.id, done: done, of: total)
                    }
                }
                outcome = .success(scan)
            } catch {
                outcome = .failure(error)
            }
            away.end(row.id)
            finishLooks(outcome, run: run)
        }
    }

    private func finishLooks(_ outcome: Result<PhotoLibrarySource.LookScan, Error>, run: Int) {
        guard run == lookRun else { return }
        lookTask = nil
        switch outcome {
        case .success(let scan):
            if let key = sealTo {
                // Locked: only the vault's key may open it. The plain copy goes with this scope.
                sealedLooks = try? KeptScanSeal.seal(KeptLooks(scan.findings, summary: scan.summary,
                                                               skippedInICloud: scan.skippedInICloud), to: key)
            } else {
                looks = scan
                looksFailure = nil
            }
        case .failure(let error):
            if error is CancellationError {
                // Stopped by leaving the screen, which may already be back: start again if so.
                if onScreen, sealTo == nil, looks == nil { startLooks() }
                return
            }
            if sealTo == nil { looksFailure = error.localizedDescription }
        }
    }

    // MARK: Choosing and moving

    /// Keeps only choices of photos still on the list, and never a favourite or hidden one.
    func dropChoicesForGonePhotos() {
        let sets = (findings?.bursts ?? []).flatMap { $0.kept + $0.extras }
            + (looks?.findings.nearDuplicates ?? []).flatMap { $0.kept + $0.extras }
        var offered = Set((findings?.oldScreenshots ?? []).map(\.id) + sets.filter(PhotoSetChoice.canGo).map(\.id))
        offered.formUnion(looks?.findings.offeredIDs ?? [])
        // Before the first scan is back, there is nothing to check the choices against yet.
        guard findings != nil else { return }
        chosen.formIntersection(offered)
    }

    func move(with model: AppModel) async {
        moving = true
        let asked = Array(chosen)
        result = await model.movePhotosToRecentlyDeleted(asked)
        moving = false
        if let current = looks {
            let gone = Set(asked).subtracting(photos.existing(asked))
            looks?.findings = current.findings.removing(gone)
        }
        await scan()
    }

    func open(_ request: CleanupGalleryRequest) {
        galleryCurrent = request.start
        gallery = request
    }

    // MARK: Locking

    /// Inglenook is locking. Returns Clean up's place to keep in the vault, or nil when Clean up isn't
    /// on screen or has nothing unsaved, and clears everything readable here either way.
    func packForLock() -> (place: CleanUpPlace, scanKey: Data?)? {
        let isKept = onScreen && CleanUpPlace.isWorthKeeping(chosen: chosen.count, isLooking: lookTask != nil)
        // The screen goes with the lock. The one reopened after Face ID says it is back.
        onScreen = false
        defer { clear(keepingScan: isKept) }
        guard isKept else {
            lookTask?.cancel()
            return nil
        }
        var scanKey: Data?
        if lookTask != nil {
            let key = KeptScanSeal.newPrivateKey()
            sealTo = key.publicKey
            scanKey = key.rawRepresentation
        }
        let place = CleanUpPlace(
            chosen: chosen.sorted(),
            looks: looks.map { KeptLooks($0.findings, summary: $0.summary, skippedInICloud: $0.skippedInICloud) },
            gallery: gallery.map { KeptGallery(title: $0.title, ids: $0.photos.map(\.id), isSet: $0.isSet, current: galleryCurrent) })
        return (place, scanKey)
    }

    /// After Face ID: puts Clean up's place back, with each photo's facts read from the library now.
    func restore(_ place: CleanUpPlace, scanKey: Data?) async {
        var kept = place.looks
        if let sealed = sealedLooks, let raw = scanKey,
           let key = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: raw) {
            kept = try? KeptScanSeal.open(sealed, with: key)
        }
        sealedLooks = nil
        sealTo = nil
        let ids = (kept?.ids ?? []) + (place.gallery?.ids ?? [])
        let facts = await photos.facts(ids: ids)
        if let kept {
            looks = PhotoLibrarySource.LookScan(findings: kept.findings(facts: facts), summary: kept.summary,
                                                skippedInICloud: kept.skippedInICloud)
            looksFailure = nil
        }
        chosen = Set(place.chosen)
        if let open = place.gallery {
            let shown = open.ids.compactMap { facts[$0] }
            if let first = shown.first {
                let start = open.current.flatMap { id in shown.first { $0.id == id }?.id } ?? first.id
                gallery = CleanupGalleryRequest(title: open.title, photos: shown, isSet: open.isSet, start: start)
                galleryCurrent = start
            }
        }
    }

    /// Forgets the visit. `keepingScan` leaves a look scan running, for a lock while Clean up is open.
    private func clear(keepingScan: Bool = false) {
        if !keepingScan {
            lookTask?.cancel()
            lookTask = nil
            lookRun += 1
            sealTo = nil
            sealedLooks = nil
            looked = (0, 0)
        }
        findings = nil
        failure = nil
        chosen = []
        moving = false
        result = nil
        looks = nil
        looksFailure = nil
        gallery = nil
        galleryCurrent = nil
        if !keepingScan { visit = nil }
    }
}
