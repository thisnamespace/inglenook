#if DEBUG
import Foundation
import InglenookCore

/// "-InglenookSeedEmails", with "-InglenookUITestMode": Capture on, two senders and an address for the test, the last
/// email at 09:12 today, and two invented ones waiting: one with a date and one with none. "-InglenookSeedEmails off" is
/// Capture off and no senders, "none" is Capture on with nobody listed yet. Only in the throwaway vault (rule 7).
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
        let day = formatter.string(from: Calendar.current.date(byAdding: .day, value: 8, to: Date()) ?? Date())
        let all = [("Ballet show", "Riverside School <office@riverside-school.example.com>", "Dear families,\nThe ballet show is on \(day) at 14:00.\nPlease send a white shirt and black shoes."),
                   ("New lockers", "Otters Swimming <hello@otters-swimming.example.org>", "The lockers take a pound coin now.")]
        return all.compactMap { subject, sender, body in try? SavedEmail.read(text: body, subject: subject, sender: sender, now: Date()).get() }
    }
}
#endif
