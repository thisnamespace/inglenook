import AuthenticationServices
import Foundation
import InglenookCore
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Google's own sign-in page in Apple's sheet, where Inglenook sees neither the password nor what is on
/// the page: only the address Google sends back at the end. The sheet makes its own requests, so the
/// caller checks the page's address with the network guard first and lists it in the Sent log.
/// It keeps no cookies, so nothing stays signed in to Google on the device but what the vault holds.
@MainActor
final class GoogleSignInSheet: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?
    private var waiting: Answer?

    /// Shows the page, and returns the address Google came back with.
    /// - Parameter scheme: the client id reversed, which only this app is given the answer for.
    func open(_ page: URL, scheme: String) async throws -> URL {
        cancel()
        return try await withCheckedThrowingContinuation { continuation in
            let answer = Answer(continuation)
            // Called on a thread of the system's choosing, so it touches nothing of this class.
            let session = ASWebAuthenticationSession(url: page, callback: .customScheme(scheme)) { @Sendable address, _ in
                if let address {
                    answer.give(.success(address))
                } else {
                    // The one error a person meets is closing the sheet.
                    answer.give(.failure(MailProblem.cancelled))
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = true
            self.session = session
            waiting = answer
            if !session.start() { answer.give(.failure(MailProblem.cancelled)) }
        }
    }

    /// Closes the sheet, as when Inglenook locks. What was waiting for it ends as cancelled.
    func cancel() {
        session?.cancel()
        session = nil
        waiting?.give(.failure(MailProblem.cancelled))
        waiting = nil
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        #if os(iOS)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let front = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return front?.keyWindow ?? ASPresentationAnchor()
        #else
        return NSApp.keyWindow ?? ASPresentationAnchor()
        #endif
    }

    /// Answers once: the sheet may call back after it was cancelled, and a continuation takes one answer.
    private final class Answer: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<URL, Error>?

        init(_ continuation: CheckedContinuation<URL, Error>) { self.continuation = continuation }

        func give(_ result: Result<URL, Error>) {
            lock.lock()
            let waiting = continuation
            continuation = nil
            lock.unlock()
            waiting?.resume(with: result)
        }
    }
}
