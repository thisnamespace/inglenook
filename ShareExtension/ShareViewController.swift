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
        let host = UIHostingController(rootView: ShareRoot(state: state, done: { [weak self] in self?.finish() }))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)

        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        work = Task { @MainActor [state] in
            state.outcome = await ShareReader.keep(items)
        }
    }

    private func finish() {
        if state.outcome == .reading {
            // Cancelled before anything was written: nothing is kept.
            work?.cancel()
            extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
        } else {
            extensionContext?.completeRequest(returningItems: nil)
        }
    }
}

@MainActor
@Observable
final class ShareState {
    var outcome: ShareOutcome = .reading
}

private struct ShareRoot: View {
    let state: ShareState
    let done: () -> Void

    var body: some View {
        ShareSheetView(outcome: state.outcome, done: done)
    }
}

/// Reads what was shared and seals it into the inbox.
enum ShareReader {
    /// Pictures read from one share. Each is scaled down first, as extensions have little memory.
    static let maxPictures = 3
    static let longestSide = 2_000
    /// The largest PDF read, the same as `CaptureHandover.maxFileBytes`.
    static let maxFileBytes = 20 * 1024 * 1024

    /// Reads the share and seals it. A line that looks like a security code is never sealed, and
    /// there is no Read it anyway here (answer 36): the rest is sealed without it, and the sheet
    /// says why and that the line can be typed into Inglenook by hand.
    static func keep(_ items: [NSExtensionItem]) async -> ShareOutcome {
        guard let root = CaptureInboxLocation.root else { return .refused(CaptureInbox.Problem.notWritten.message) }
        let folder = CaptureInboxFolder(root: root)
        // Refused before any reading when Capture is off or the inbox is full.
        guard folder.publicKey() != nil else { return .refused(CaptureInbox.Problem.captureOff.message) }
        folder.deleteExpired(now: Date())
        guard folder.waiting().count < CaptureInbox.maxItems else { return .refused(CaptureInbox.Problem.full.message) }

        let shared = await read(items)
        guard !Task.isCancelled else { return .reading }
        let leftOut = CaptureInbox.Item.leftOut(text: shared.text, link: shared.link)
        // `prepare` leaves out every line with a code, and `put` refuses an item that still has one.
        switch CaptureInbox.Item.prepare(kind: shared.kind, text: shared.text, link: shared.link, sharedAt: Date(),
                                         pictures: shared.pictures) {
        case .success(let item):
            if let problem = folder.put(item, now: Date()) { return .refused(problem.message) }
            return leftOut > 0 ? .leftOut(SecurityCodes.leftOutOfShare(leftOut, keptRest: true)) : .kept
        case .failure(.securityCode):
            return .leftOut(SecurityCodes.leftOutOfShare(max(leftOut, 1), keptRest: false))
        case .failure(let problem):
            return .refused(problem.message)
        }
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
                // Before the address, since a file from Files has one too.
                if provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) {
                    if let data = await data(from: provider, type: .pdf), data.count <= maxFileBytes {
                        shared.add(try? await CapturePDFText.text(in: data))
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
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
