import Foundation
import InglenookCore

/// Look up book details (30 Dec 2026): one book at a time, at Open Library, on a tap. Only its ISBN goes, or its title
/// and author, through the network guard, and only with Book details on. Each is a line in the Sent log, which never
/// says which book it was.
extension AppModel {
    var bookDetailsOn: Bool { vault.policy.grant(for: .bookDetails).access > .off }

    /// What Open Library knows of this book, or why there is nothing, in words for the screen. It goes on if the person
    /// leaves, and what it finds is then on Home, with the form as it was.
    /// - Parameter bookID: the one being changed. Nil for a new one.
    func lookUpBook(_ book: Book, changing bookID: UUID? = nil, for screen: AwayWatch? = nil) async -> (found: [BookLookUp.Found], note: String?) {
        guard booksOpen else { return ([], "Unlock Inglenook first.") }
        guard bookDetailsOn else { return ([], "Look up book details is off, so nothing was sent.") }
        guard let request = BookLookUp.request(for: book) else { return ([], "Add a title or scan the barcode first.") }
        if isUITest {
            // No network in UI tests: an invented book.
            return ([BookLookUp.Found(title: book.title.isEmpty ? "The Orchard Keeper's Map" : book.title, author: book.author ?? "Sana Holt", year: 2021, pages: 288)], nil)
        }
        let networkGuard = vault.networkGuard, bytes = request.url?.query?.utf8.count ?? 0
        let kept = KeptBook(bookID: bookID, book: book)
        let job = AwayResult(kind: .book, name: book.title.isEmpty ? "A book" : book.title, sources: [.bookDetails], again: .book(kept))
        do {
            let found = try await keepGoing(job, for: screen, { [weak self] _ -> [BookLookUp.Found] in
                guard let self, self.state == .unlocked else { throw LockedMeanwhile() }
                let line = self.beginSend(EgressRecord(host: BookLookUp.host, purpose: "Book details", sources: [.bookDetails], bytesSent: bytes))
                let sent: GuardedHTTP.Result
                do {
                    sent = try await GuardedHTTP.send(request, networkGuard: networkGuard, atMost: BookLookUp.mostBytes, within: BookLookUp.longest)
                    self.finishSend(line, .answered)
                } catch {
                    self.finishSend(line, SendOutcome.of(error))
                    throw error
                }
                return try BookLookUp.found(in: sent.data)
            }, found: { found in
                job.ended(.book(kept, found), total: found.count, found: found.count)
            })
            guard let found else { return ([], nil) }
            return (found, found.isEmpty ? "\(BookLookUp.name) doesn't know that one." : nil)
        } catch BrainError.provider(let status, _) {
            return ([], status == 429 ? "\(BookLookUp.name) asks for a pause between look-ups. Try again in a minute." : "\(BookLookUp.name) answered with an error (\(status)).")
        } catch is NetworkGuardError {
            return ([], "Look up book details is off, so nothing was sent.")
        } catch is BookLookUp.Problem {
            return ([], "\(BookLookUp.name) sent something Inglenook couldn't read.")
        } catch {
            return ([], "The look-up didn't finish. Check the connection and try again.")
        }
    }
}
