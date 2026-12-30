#if DEBUG
import Foundation
import InglenookCore

/// "-InglenookSeedEmails", with "-InglenookUITestMode": Capture on, two senders and an address for the test, the last
/// email at 09:12 today, and invented ones waiting: one in its own words with a date, one with none, and three as Apple's AI
/// writes them, with an event and what to bring, bills and a renewal, and a payment and a refund. "-InglenookSeedEmails off" is
/// Capture off and no senders, "none" is Capture on with nobody listed yet. Add "-InglenookSeedSpent" for payments, with money
/// open, and "-InglenookSeedBills" for a renewal that is there already. Only in the throwaway vault (rule 7).
@MainActor
enum EmailsSeed {
    private static let arguments = ProcessInfo.processInfo.arguments
    static let isOn = arguments.contains("-InglenookUITestMode") && arguments.contains("-InglenookSeedEmails")
    private static var kind: String {
        guard let flag = arguments.firstIndex(of: "-InglenookSeedEmails"), flag + 1 < arguments.count else { return "" }
        return arguments[flag + 1]
    }

    static func vault(_ fresh: Vault) -> Vault {
        var vault = fresh
        guard kind != "off" else { return vault }
        vault.policy.set(Grant(access: .read), for: .capture)
        guard kind != "none" else { return vault }
        for (text, isYou) in [("Riverside School, office@riverside-school.example.com", false), ("Otters Swimming, hello@otters-swimming.example.org", false),
                              ("robin@example.com", true)] {
            if let sender = try? WatchedSender.read(text, isYou: isYou) { try? vault.emailWatch.add(sender) }
        }
        vault.emailWatch.came(at: Calendar.current.date(bySettingHour: 9, minute: 12, second: 0, of: Date()) ?? Date())
        return vault
    }

    static var waiting: [SavedEmail] {
        guard kind != "off", kind != "none" else { return [] }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEEE d MMMM"
        func day(_ away: Int) -> String { formatter.string(from: Calendar.current.date(byAdding: .day, value: away, to: Date()) ?? Date()) }
        let all = [
            ("Ballet show", "Riverside School <office@riverside-school.example.com>", "Dear families,\nThe ballet show is on \(day(8)) at 14:00.\nPlease send a white shirt and black shoes."),
            ("New lockers", "Otters Swimming <hello@otters-swimming.example.org>", "The lockers take a coin now."),
            ("Your appointment", "Mill Lane Dental <hello@mill-lane-dental.example.com>", "Event: Dentist, \(day(4)), 09:30, Mill Lane Dental, Ella\nBring: a list of medicines\nTo do: Fill in the form, \(day(3))"),
            ("Your January bill", "Quayside Energy <bills@quayside-energy.example.com>", "- **Pay:** Quayside Energy, £84.20, \(day(6))\n- **Renews:** Film service, £12.99 a month, \(day(12))"),
            ("Thanks for your order", "Bramble Books <shop@bramble-books.example.com>", "Paid: Bramble Books, £8.50, \(day(-1))\nRefund: Bramble Books, £6.00")
        ]
        return all.compactMap { subject, sender, body in try? SavedEmail.read(text: body, subject: subject, sender: sender, now: Date()).get() }
    }
}
#endif
