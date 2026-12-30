#if DEBUG
import Foundation
import InglenookCore

/// "-InglenookSeedNews", with "-InglenookUITestMode": News headlines on with five to read, and two podcasts chosen.
/// "-InglenookSeedNews off" has neither. The headlines are invented, one of them upsetting, and no server is asked. Only in
/// the throwaway vault (rule 7).
@MainActor
enum NewsSeed {
    private static let arguments = ProcessInfo.processInfo.arguments
    static let isOn = arguments.contains("-InglenookUITestMode") && arguments.contains("-InglenookSeedNews")
    private static var isOff: Bool {
        guard let flag = arguments.firstIndex(of: "-InglenookSeedNews"), flag + 1 < arguments.count else { return false }
        return arguments[flag + 1] == "off"
    }

    static func vault(_ fresh: Vault) -> Vault {
        var vault = fresh
        guard !isOff else { return vault }
        vault.policy.set(Grant(access: .read), for: .calendar)
        vault.policy.set(Grant(access: .read), for: .news)
        vault.mornings.setCount(5)
        for podcast in Podcast.offered { try? vault.mornings.add(podcast) }
        return vault
    }

    /// Read from a feed, as the real ones are.
    static var headlines: [Headline]? {
        let titles = ["Harbour bridge opens a year early", "Two hurt in motorway crash", "Schools to start the day with a mile walk", "Rare owl seen on city library roof",
                      "Village bakes its longest loaf", "New night train sells out in an hour", "Lost tortoise found four miles from home"]
        let items = titles.enumerated().map { index, title in
            "<item><title><![CDATA[\(title)]]></title><link>https://www.bbc.co.uk/news/articles/invented\(index)</link></item>"
        }
        return try? HeadlineFeed.read(Data("<rss version=\"2.0\"><channel><title>BBC News</title>\(items.joined())</channel></rss>".utf8))
    }
}
#endif
