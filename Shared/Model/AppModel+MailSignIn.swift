import Foundation
import InglenookCore

// Signing in to Google for Gmail, and out again. Nothing starts until the user picks Read only or Read and
// write in Settings, Connections, Gmail, and only in a build with a Google client id (`GoogleClient.inBuild`).
// The refresh token is in the vault, the access token in memory, and neither is ever in the Sent log.
extension AppModel {
    /// The client id this build was made with (`INGLENOOK_GMAIL_CLIENT_ID` in project.yml), or nil.
    var gmailClient: GoogleClient? {
        #if DEBUG
        if MailSeed.isOn { return MailSeed.client }
        #endif
        guard !isUITest else { return nil }
        return GoogleClient.inBuild(Bundle.main.object(forInfoDictionaryKey: GoogleClient.infoKey) as? String)
    }

    var mailState: MailState { vault.mailState(client: gmailClient) }

    /// What `setGrant` keeps for Gmail. A level Google has already agreed to is kept as it is. A higher one,
    /// or a sign-in that has ended, opens Google's page first, and stays as it was if that isn't finished.
    /// Off signs out.
    func mailGrant(_ asked: Grant) async -> Grant {
        let before = vault.policy.grant(for: .gmail)
        guard !mail.signingIn else { return before }
        mail.note = nil
        guard asked.access > .off else {
            if vault.mail.isSignedIn || before.access > .off { await signOutOfGoogle() }
            return asked
        }
        if vault.mail.isSignedIn, asked.access <= vault.mail.granted { return asked }
        var kept = asked
        do {
            let agreed = try await signInToGoogle(for: asked.access)
            kept.access = min(asked.access, agreed)
            if agreed < asked.access {
                mail.note = MailNote(text: "Google gave leave to read only, so Inglenook can't archive. Choose Read and write again, and tick every box on Google's page.", worked: false)
            }
            // The dates and groups were read under the old sign-in.
            mail.lookedAt = nil
            return kept
        } catch {
            if state == .unlocked { mail.note = MailNote(text: MailProblem(error).message, worked: false) }
            kept.access = vault.mail.isSignedIn ? before.access : .off
            return kept
        }
    }

    /// Google's page, then the code swapped for tokens. Returns what Google agreed to.
    private func signInToGoogle(for access: AccessLevel) async throws -> AccessLevel {
        guard let client = gmailClient else { throw MailProblem.notSetUp }
        let mark = openMark
        mail.signingIn = true
        defer { mail.signingIn = false }
        #if DEBUG
        if MailSeed.isOn {
            let tokens = MailSeed.tokens(for: access)
            mail.tokens = tokens
            update { _ = $0.mail.signIn(tokens) }
            return tokens.grantedAccess
        }
        #endif
        let networkGuard = GoogleOAuth.signInGuard(for: access)
        // Both are new for each sign-in, and only ever in memory.
        let pkce = PKCE(), expected = GoogleOAuth.newState()
        let page = try GoogleOAuth.authoriseURL(client: client, access: access, pkce: pkce, state: expected,
                                                loginHint: vault.mail.address)
        // Apple's sheet makes the page's requests itself, so the guard is asked here (rule 2).
        try networkGuard.check(page)
        let back = try await logged(EgressRecord(host: page.host ?? "", purpose: "Google's sign-in page", sources: [.gmail], bytesSent: 0)) {
            try await mail.sheet.open(page, scheme: client.redirectScheme)
        }
        // Another app may have been opened to sign in, and Inglenook locked behind it: the code is dropped.
        guard stillOpen(mark) else { throw MailProblem.lockedMeanwhile }
        let code = try GoogleOAuth.code(fromRedirect: back, client: client, expectedState: expected)
        let tokens = try await googleTokens(GoogleOAuth.tokenRequest(client: client, code: code, pkce: pkce),
                                            networkGuard: networkGuard, purpose: "Finished signing in to Google")
        guard stillOpen(mark) else { throw MailProblem.lockedMeanwhile }
        var account = vault.mail
        guard account.signIn(tokens) else { throw MailProblem.noPermission }
        mail.tokens = tokens
        update { $0.mail = account }
        saveNow()
        return tokens.grantedAccess
    }

    /// One request to Google's token address. The answer is read and never logged.
    private func googleTokens(_ request: URLRequest, networkGuard: NetworkGuard, purpose: String) async throws -> GoogleTokens {
        let sent = try await logged(EgressRecord(host: request.url?.host ?? "", purpose: purpose, sources: [.gmail],
                                                 bytesSent: request.httpBody?.count ?? 0)) {
            try await GuardedHTTP.send(request, networkGuard: networkGuard)
        }
        return try GoogleOAuth.tokens(from: sent.data)
    }

    /// Tells Google to forget the sign-in, then deletes it here whatever Google says.
    func signOutOfGoogle() async {
        let mark = openMark
        let token = vault.mail.refreshToken
        var told = true
        if !token.isEmpty, !isUITest {
            let request = GoogleOAuth.revokeRequest(token: token)
            do {
                _ = try await logged(EgressRecord(host: request.url?.host ?? "", purpose: "Signed out of Google", sources: [.gmail],
                                                  bytesSent: request.httpBody?.count ?? 0)) {
                    try await GuardedHTTP.send(request, networkGuard: GoogleOAuth.signOutGuard)
                }
            } catch {
                // Google answers 400 for a sign-in that is already over, which is what was wanted.
                if case .provider(400, _)? = error as? BrainError {} else { told = false }
            }
        }
        guard stillOpen(mark) else { return }
        mail.clear()
        update { $0.signOutOfMail() }
        saveNow()
        mail.note = told
            ? MailNote(text: "Signed out. The sign-in is deleted.", worked: true)
            : MailNote(text: "The sign-in is deleted here, but Google couldn't be told. Remove Inglenook under Security in your Google account.", worked: false)
    }

    /// Google said the sign-in no longer works: it is deleted, and the screens ask to sign in again.
    func googleEndedTheSignIn() {
        guard state == .unlocked else { return }
        mail.tokens = nil
        update { $0.mail.endedElsewhere() }
    }

    // MARK: Requests

    /// A working access token, renewed when it is about to run out.
    private func gmailToken(renewing: Bool = false) async throws -> String {
        if !renewing, let tokens = mail.tokens, tokens.isFresh() { return tokens.accessToken }
        guard let client = gmailClient else { throw MailProblem.notSetUp }
        guard vault.mail.isSignedIn else { throw MailProblem.signedOutByGoogle }
        let mark = openMark
        do {
            let tokens = try await googleTokens(GoogleOAuth.refreshRequest(client: client, refreshToken: vault.mail.refreshToken),
                                                networkGuard: vault.mailGuard, purpose: "Renewed the Google sign-in")
            guard stillOpen(mark) else { throw MailProblem.lockedMeanwhile }
            mail.tokens = tokens
            if tokens.refreshToken != nil { update { $0.mail.renewed(tokens) } }
            return tokens.accessToken
        } catch {
            guard stillOpen(mark) else { throw MailProblem.lockedMeanwhile }
            if MailProblem(error) == .signedOutByGoogle { googleEndedTheSignIn() }
            throw error
        }
    }

    /// One request to Gmail, through the network guard, which allows Google's hosts only while Gmail is on.
    /// A token Gmail refuses is renewed once. The caller lists the work in the Sent log: one line for a look
    /// through many emails, not one for each.
    func gmail(_ request: (_ accessToken: String) throws -> URLRequest) async throws -> Data {
        #if DEBUG
        if MailSeed.isOn { return try MailSeed.answer(to: request("pretend"), networkGuard: vault.mailGuard) }
        #endif
        let mark = openMark
        let first = try request(try await gmailToken())
        do {
            let answer = try await GuardedHTTP.send(first, networkGuard: vault.mailGuard)
            guard stillOpen(mark) else { throw MailProblem.lockedMeanwhile }
            return answer.data
        } catch BrainError.provider(status: 401, message: _) {
            guard stillOpen(mark) else { throw MailProblem.lockedMeanwhile }
            let again = try request(try await gmailToken(renewing: true))
            do {
                let answer = try await GuardedHTTP.send(again, networkGuard: vault.mailGuard)
                guard stillOpen(mark) else { throw MailProblem.lockedMeanwhile }
                return answer.data
            } catch BrainError.provider(status: 401, message: _) {
                googleEndedTheSignIn()
                throw MailProblem.signedOutByGoogle
            }
        }
    }

    /// Runs some work with Gmail under one line in the Sent log, or throws when Gmail isn't ready.
    func gmailWork<T>(_ purpose: String, _ work: () async throws -> T) async throws -> T {
        guard mailState == .on else { throw mailState == .signInAgain ? MailProblem.signedOutByGoogle : .off }
        return try await logged(EgressRecord(host: GmailAPI.host, purpose: purpose, sources: [.gmail], bytesSent: 0), work)
    }

    /// The address signed in with, asked for once after signing in.
    func learnGmailAddress() async {
        guard mailState == .on, vault.mail.address.isEmpty else { return }
        let mark = openMark
        guard let data = try? await gmailWork("Asked Gmail which account this is", { try await gmail { GmailAPI.profile(accessToken: $0) } }),
              stillOpen(mark), let address = try? GmailReader.address(fromProfile: data) else { return }
        update { $0.mail.setAddress(address) }
    }
}
