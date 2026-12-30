#if DEBUG
import Foundation

/// The pretend home's pinned pictures (`PretendHome`), by the rules the real one keeps. Debug builds only, and every
/// picture in it is drawn for the tests.
public struct PretendPins: Sendable {
    public struct Pin: Sendable {
        public var id: String
        public var title: String?
        public var until: String?
        public var screens: [String]
        /// The phone it came from. Nil for one put up at home.
        public var phone: String?
        public var jpeg: Data

        public init(id: String, title: String?, until: String?, screens: [String], phone: String? = nil, jpeg: Data) {
            self.id = id
            self.title = title
            self.until = until
            self.screens = screens
            self.phone = phone
            self.jpeg = jpeg
        }
    }

    public var up: [Pin] = []
    public var screens: [HomePinScreen] = []
    public var most = 12
    /// The name each phone gave when it was linked.
    var names: [String: String] = [:]

    public init() {}
}

extension PretendExtras {
    mutating func answerPins(_ plain: Data, phone: String, now: Date) throws -> [String: Any] {
        let ask = try JSONDecoder().decode(HomePinChange.Body.self, from: plain)
        // Each is deleted once its last day is over, by the home's own clock.
        let today = MealDay.stamp(now, calendar: calendar)
        pins.up.removeAll { pin in pin.until.map { $0 < today } ?? false }
        switch ask.do {
        case nil:
            return try pinned(by: phone)
        case "picture":
            var fields = try pinned(by: phone)
            let found = pins.up.first { $0.id == ask.id }
            fields["result"] = found == nil ? ["ok": false, "why": "not_clear"] as [String: Any] : ["ok": true] as [String: Any]
            fields["picture"] = found.map { HomeLinkSeal.text($0.jpeg) }
            return fields
        default:
            let result = once(ask.once, phone) { $0.changePins(ask, phone: phone, today: today) }
            var fields = try pinned(by: phone)
            fields["result"] = result
            return fields
        }
    }

    private mutating func changePins(_ ask: HomePinChange.Body, phone: String, today: String) -> String? {
        guard let id = ask.id, !id.isEmpty else { return "not_clear" }
        switch ask.do {
        case "take_down":
            // Gone already is what was wanted.
            pins.up.removeAll { $0.id == id }
            return nil
        case "put":
            guard let jpeg = ask.jpeg.flatMap(HomeLinkSeal.data), let read = PlainJPEG.pixelsOnly(jpeg) else { return "not_a_picture" }
            guard jpeg.count <= HomePinPicture.mostBytes, max(read.width, read.height) <= HomePinPicture.longestSide else { return "too_big" }
            if let until = ask.until, until < today { return "not_clear" }
            let known = pins.screens.map(\.id).filter { ask.screens?.contains($0) ?? true }
            guard pins.screens.isEmpty || !known.isEmpty else { return "not_clear" }
            pins.up.removeAll { $0.id == id }
            guard pins.up.count < pins.most else { return "full" }
            pins.up.append(PretendPins.Pin(id: id, title: ask.title, until: ask.until, screens: known, phone: phone, jpeg: jpeg))
            return nil
        default: return "not_clear"
        }
    }

    private func pinned(by phone: String) throws -> [String: Any] {
        let list = pins.up.map { pin in
            HomePin(id: pin.id, title: pin.title, until: pin.until, screens: pin.screens, from: pin.phone.flatMap { pins.names[$0] }, canTakeDown: true)
        }
        return ["pins": try Self.object(list), "screens": try Self.object(pins.screens), "most": pins.most]
    }
}
#endif
