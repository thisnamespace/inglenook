import Foundation

/// The iCloud link in an invite, found in whatever was pasted: the link alone, or a whole message with
/// the link in it. Only iCloud's own share links pass, so nothing else pasted is ever looked up.
public enum FamilyInviteLink {
    static let hosts: Set<String> = ["icloud.com", "www.icloud.com", "icloud.com.cn", "www.icloud.com.cn"]

    public static let notALink = "That isn't an invite link. On the phone that sent the invite, tap Invite an adult, then Copy Link, and paste that here."

    /// iCloud answers the same whether an invite was withdrawn or was never for this account.
    public static let notForYou = "iCloud says this invite isn't for the Apple Account on this phone, or it has been withdrawn. Ask the other adult to tap Invite an adult, then Add Access, and add the address your Apple Account uses. Then try the link again."

    public static func url(in pasted: String) -> URL? {
        for word in pasted.split(whereSeparator: { $0.isWhitespace || "<>\"".contains($0) }) {
            guard let url = URL(string: String(word)), url.scheme?.lowercased() == "https",
                  let host = url.host?.lowercased(), hosts.contains(host), url.user == nil, url.port == nil,
                  url.path.hasPrefix("/share/"), url.path.count > "/share/".count else { continue }
            return url
        }
        return nil
    }
}
