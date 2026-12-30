import Foundation
import InglenookCore

// "What's the news?", the headlines after "Good morning", and "Then play" (30 Dec 2026). The rules are `BBCNews`,
// `HeadlineRound`, `NewsAsk` and `MorningExtras` in InglenookCore. A headline is someone else's words: it is shown and
// said, and never kept with the conversation, told to a brain or learned from. A turn's own reply says only how many.

/// The headlines while Inglenook is open. In memory only, and empty once it locks.
@MainActor
final class NewsDesk {
    fileprivate var all: [Headline] = []
    fileprivate var at = Date.distantPast
    /// Which one is being read out, or was last, so "Tell me more" is about it.
    fileprivate var said: Int?

    func clear() {
        all = []
        at = .distantPast
        said = nil
    }
}

/// Under a turn in the conversation: the headlines it read, and what to play next. In memory only.
struct NewsTurn {
    var round: HeadlineRound?
    /// Offered after the morning.
    var play: [Podcast] = []
    /// False for a turn about headlines that are listed under the one before.
    var showsList = true

    var hasRows: Bool { (showsList && round?.headlines.isEmpty == false) || !play.isEmpty }
}

extension AppModel {
    // MARK: Getting them

    /// The headlines to read now, or nil when they are off or didn't come. What came in the last 15 minutes is used
    /// again, with nothing sent.
    func headlines(now: Date = Date()) async -> (round: HeadlineRound?, asked: Bool) {
        guard state == .unlocked, vault.newsOn else { return (nil, false) }
        var asked = false
        if news.all.isEmpty || abs(now.timeIntervalSince(news.at)) > BBCNews.goodFor {
            asked = true
            doing(.headlines)
            let found = await fetchHeadlines()
            doing(nil)
            guard let found, state == .unlocked else { return (nil, true) }
            news.all = found
            news.at = now
        }
        let mornings = vault.mornings
        return (HeadlineRound.choose(from: news.all, count: mornings.count, gentle: mornings.isGentle(at: now, calendar: .current)), asked)
    }

    private func fetchHeadlines() async -> [Headline]? {
        // A UI test reaches no server: invented ones (`NewsSeed`).
        #if DEBUG
        if isUITest { return NewsSeed.headlines }
        #endif
        guard let request = BBCNews.request() else { return nil }
        let mark = openMark, networkGuard = vault.newsGuard
        let line = beginSend(EgressRecord(host: BBCNews.host, purpose: BBCNews.purpose, sources: [.news], bytesSent: 0))
        do {
            let came = try await GuardedHTTP.fetch(request, networkGuard: networkGuard, atMost: HeadlineFeed.maxBytes, within: BBCNews.longest)
            // Sent on somewhere else is no answer, and nothing goes there.
            finishSend(line, came.movedTo == nil ? .answered : .refused)
            guard stillOpen(mark), came.movedTo == nil, !came.wasCut else { return nil }
            return try? HeadlineFeed.read(came.data)
        } catch {
            finishSend(line, SendOutcome.of(error))
            return nil
        }
    }

    // MARK: Saying them

    /// "What's the news?", "Tell me more" and "Play Today in Focus". False when it was none of these.
    func answerNews(_ text: String, exchange id: Exchange.ID, spoken: Bool) async -> Bool {
        let before = exchanges.firstIndex { $0.id == id }.flatMap { $0 > 0 ? exchanges[$0 - 1].news : nil }
        let name = vault.app.assistantName
        if let round = before?.round, let story = NewsAsk.story(text, among: round.headlines, said: news.said, name: name) {
            await open(story, of: round, in: id, spoken: spoken)
            return true
        }
        if let podcast = vault.mornings.podcast(askedFor: text, afterMorning: before?.play.isEmpty == false, name: name) {
            await play(podcast, in: id, spoken: spoken)
            return true
        }
        guard NewsAsk.isForHeadlines(text, name: name) else { return false }
        guard vault.newsOn else {
            // Web search answers it as before, if that is on.
            guard !vault.webSearchOn else { return false }
            tellPlainly("News headlines is off, so I can't look. Switch it on in Settings, Connections, and I read you the BBC's.", in: id, spoken: spoken)
            return true
        }
        let mark = openMark, came = await headlines()
        guard stillOpen(mark) else { return true }
        guard let round = came.round else {
            answer(id, reply: HeadlineRound.didNotCome, web: nil, sentTo: BBCNews.host, plainly: true)
            setNews(NewsTurn(), for: id)
            sayNews([HeadlineRound.didNotCome], round: nil, headlinesFrom: 0, aloud: spoken || vault.readAnswersAloud)
            return true
        }
        answer(id, reply: round.line, web: nil, sentTo: came.asked ? BBCNews.host : nil, plainly: true)
        setNews(NewsTurn(round: round), for: id)
        sayNews(round.spoken, round: round, headlinesFrom: 0, aloud: spoken || vault.readAnswersAloud)
        return true
    }

    /// The day, then the headlines and what to play, each only if it was chosen.
    /// - Parameters:
    ///   - id: the turn it answers. Nil from the button in Settings, which only says it.
    ///   - staysHere: it says how a line or the trains are running, which is held in memory only.
    func sayMorning(_ words: String, in id: Exchange.ID?, staysHere: Bool = false) async {
        let mark = openMark, mornings = vault.mornings
        let wanted = vault.newsOn && mornings.inMorning
        var round: HeadlineRound?, asked = false
        if wanted { (round, asked) = await headlines() }
        guard stillOpen(mark) else { return }
        var parts = [words]
        var shown = words
        if wanted {
            let line = round?.line ?? HeadlineRound.didNotCome
            parts += round?.spoken ?? [line]
            shown += "\n\n" + line
        }
        if let play = mornings.playWords { parts.append(play) }
        if let id {
            answer(id, reply: shown, web: nil, sentTo: asked ? BBCNews.host : nil, plainly: true)
            if wanted || !mornings.podcasts.isEmpty { setNews(NewsTurn(round: round, play: mornings.podcasts), for: id) }
            if staysHere { keepHere(id) }
        }
        // With only the day to say, it is said in the voice's own way, as any answer is.
        guard parts.count > 1 else { return AnswerSpeaker.shared.speak(words, voice: vault.voice) }
        sayNews(parts, round: round, headlinesFrom: 1, aloud: true)
    }

    /// - Parameter start: where in `parts` the round's own words begin.
    private func sayNews(_ parts: [String], round: HeadlineRound?, headlinesFrom start: Int, aloud: Bool) {
        news.said = nil
        guard aloud else { return }
        #if os(iOS)
        HandsFreeCall.shared.cutsIn = { [weak self] words in self?.exchanges.last?.news?.round != nil && NewsAsk.isForMore(words) }
        #endif
        AnswerSpeaker.shared.speak(parts, voice: vault.voice) { [weak self] index in
            if let headline = round?.headline(at: index - start) { self?.news.said = headline }
        }
    }

    private func tellPlainly(_ words: String, in id: Exchange.ID, spoken: Bool) {
        answer(id, reply: words, web: nil, plainly: true)
        if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice, plainly: true) }
    }

    // MARK: Opening one

    private func open(_ story: NewsAsk.Story, of round: HeadlineRound, in id: Exchange.ID, spoken: Bool) async {
        switch story {
        case .which:
            tellPlainly("Which one? Say \u{201C}the first one\u{201D}, or a word from it.", in: id, spoken: spoken)
        case .open(let index):
            guard round.headlines.indices.contains(index) else { return }
            answer(id, reply: "Opened at the BBC.", web: nil, plainly: true)
            if await !openLink(round.headlines[index].link) { tellPlainly("Nothing on this device could open that.", in: id, spoken: spoken) }
        }
        // So "the second one" can follow, without the list again.
        setNews(NewsTurn(round: round, showsList: false), for: id)
    }

    private func play(_ podcast: Podcast, in id: Exchange.ID, spoken: Bool) async {
        answer(id, reply: "Opened \(podcast.name) in Podcasts.", web: nil, plainly: true)
        if let link = podcast.link, await openLink(link) { return }
        tellPlainly("Podcasts couldn't open it.", in: id, spoken: spoken)
    }

    /// Opens a story or a podcast, on the person's own tap or words. The link says which one and nothing else.
    func openLink(_ link: URL) async -> Bool {
        // A UI test stays in the app.
        isUITest ? true : await SystemHandOff.open(link)
    }
}
