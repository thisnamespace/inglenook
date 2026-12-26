import Observation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Inglenook in the share sheet (roadmap 2.4, step 5; docs/plans/capture.md, option D).
///
/// It reads the text of what you share on this device, drops any picture, and seals the text to
/// Capture's public key in the app group. Only Inglenook, after Face ID, can open it. This target is
/// built from a handful of files with no vault, no keys, no model and no network (rule 10).
@objc(ShareViewController)
final class ShareViewController: UIViewController {
    private let state = ShareState()
    private var work: Task<Void, Never>?

    override func viewDidLoad() {
        super.viewDidLoad()
        let host = UIHostingController(rootView: ShareRoot(state: state, done: { [weak self] in self?.finish() },
                                                           readAnyway: { [weak self] in self?.readAnyway() }))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)

        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        work = Task { @MainActor [state] in
            let read = await ShareReader.keep(items)
            state.pending = read.pending
            state.outcome = read.outcome
        }
    }

    private func finish() {
        if state.outcome == .reading {
            // Cancelled before anything was written: nothing is kept.
            work?.cancel()
            extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
        } else {
            // Lines were left out and Done was tapped: the rest is sealed, without them.
            if case .leftOut = state.outcome, let pending = state.pending {
                state.pending = nil
                _ = ShareReader.seal(pending, readCodes: false)
            }
            extensionContext?.completeRequest(returningItems: nil)
        }
    }

    /// Read it anyway: every line is sealed, the ones that looked like a code too.
    private func readAnyway() {
        guard let pending = state.pending else { return }
        state.pending = nil
        state.outcome = ShareReader.seal(pending, readCodes: true)
    }
}

@MainActor
@Observable
final class ShareState {
    var outcome: ShareOutcome = .reading
    /// What was read, in memory only while the sheet asks about lines it left out.
    var pending: ShareReader.Pending?
}

private struct ShareRoot: View {
    let state: ShareState
    let done: () -> Void
    let readAnyway: () -> Void

    var body: some View {
        ShareSheetView(outcome: state.outcome, done: done, readAnyway: state.pending == nil ? nil : readAnyway)
    }
}

/// Reads what was shared and seals it into the inbox.
enum ShareReader {
    /// Pictures read from one share. Each is scaled down first, as extensions have little memory.
    static let maxPictures = 3
    static let longestSide = 2_000

    /// What was read from a share, held in memory while the sheet asks about lines it left out.
    struct Pending {
        var kind: CaptureInbox.Item.Kind
        var text: String
        var link: String?
        var pictures: [CapturePicture]
        var sharedAt: Date
    }

    /// Reads the share and seals it, or, when some lines look like a one-time code or a sign-in
    /// message, holds it in memory and says why, so the sheet can offer Read it anyway.
    static func keep(_ items: [NSExtensionItem]) async -> (outcome: ShareOutcome, pending: Pending?) {
        guard let root = CaptureInboxLocation.root else { return (.refused(CaptureInbox.Problem.notWritten.message), nil) }
        let folder = CaptureInboxFolder(root: root)
        // Refused before any reading when Capture is off or the inbox is full.
        guard folder.publicKey() != nil else { return (.refused(CaptureInbox.Problem.captureOff.message), nil) }
        folder.deleteExpired(now: Date())
        guard folder.waiting().count < CaptureInbox.maxItems else { return (.refused(CaptureInbox.Problem.full.message), nil) }

        let shared = await read(items)
        guard !Task.isCancelled else { return (.reading, nil) }
        let pending = Pending(kind: shared.kind, text: shared.text, link: shared.link, pictures: shared.pictures,
                              sharedAt: Date())
        let leftOut = CaptureInbox.Item.leftOut(text: shared.text, link: shared.link)
        guard leftOut > 0 else { return (seal(pending, readCodes: false), nil) }
        let rest = CaptureInbox.Item.make(kind: shared.kind, text: shared.text, link: shared.link, sharedAt: pending.sharedAt)
        let then = rest == nil ? "Done keeps nothing." : "Done keeps the rest for Inglenook."
        return (.leftOut(SecurityCodes.why(leftOut) + " " + then), pending)
    }

    /// Seals what was read into the inbox. `readCodes`: Read it anyway was tapped, so no line is left out.
    static func seal(_ pending: Pending, readCodes: Bool) -> ShareOutcome {
        guard let root = CaptureInboxLocation.root else { return .refused(CaptureInbox.Problem.notWritten.message) }
        let folder = CaptureInboxFolder(root: root)
        let item: CaptureInbox.Item
        switch CaptureInbox.Item.prepare(kind: pending.kind, text: pending.text, link: pending.link, sharedAt: pending.sharedAt,
                                         pictures: pending.pictures, readCodes: readCodes) {
        case .success(let prepared): item = prepared
        case .failure(let problem): return .refused(problem.message)
        }
        if let problem = folder.put(item, now: Date(), readCodes: readCodes) { return .refused(problem.message) }
        return .kept
    }

    private struct Shared {
        var kind = CaptureInbox.Item.Kind.text
        var texts: [String] = []
        var link: String?
        /// Fingerprints of the pictures whose text was read, never the pictures.
        var pictures: [CapturePicture] = []

        var text: String { texts.joined(separator: "\n") }

        mutating func add(_ words: String?) {
            guard let words = words?.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty,
                  !texts.contains(where: { $0.contains(words) }) else { return }
            texts.append(words)
        }
    }

    private static func read(_ items: [NSExtensionItem]) async -> Shared {
        var shared = Shared()
        var pictures = 0
        for item in items {
            for provider in item.attachments ?? [] {
                if Task.isCancelled { return shared }
                if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                    guard pictures < maxPictures else { continue }
                    pictures += 1
                    // The picture is held only while Vision reads it, then dropped.
                    if let data = await data(from: provider, type: .image),
                       let words = try? await CaptureImageText.text(in: data, longestSide: longestSide),
                       !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        shared.add(words)
                        // Of the bytes as shared, before any scaling, so the same file in Photos matches exactly.
                        shared.pictures.append(CapturePicture(of: data))
                    }
                    shared.kind = .image
                } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                    // Only the address is kept. It is never opened (rule 1).
                    if shared.link == nil, let url = await object(URL.self, from: provider), !url.isFileURL {
                        shared.link = url.absoluteString
                        if shared.kind == .text && shared.texts.isEmpty { shared.kind = .link }
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    shared.add(await object(String.self, from: provider))
                }
            }
            // Safari's page title, or a note typed in the share sheet.
            shared.add(item.attributedContentText?.string)
        }
        return shared
    }

    private static func object<T: _ObjectiveCBridgeable>(_ type: T.Type, from provider: NSItemProvider) async -> T?
    where T._ObjectiveCType: NSItemProviderReading {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: type) { object, _ in
                continuation.resume(returning: object)
            }
        }
    }

    private static func data(from provider: NSItemProvider, type: UTType) async -> Data? {
        await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                continuation.resume(returning: data)
            }
        }
    }
}
