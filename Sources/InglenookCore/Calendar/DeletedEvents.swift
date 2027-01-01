import Foundation

// Recently deleted events (Michael's decision, 1 Jan 2027). Apple's Calendar has no bin, so an event deleted in
// Inglenook is copied into the vault first, and can be put back for 30 days. It is a copy of a source's contents, so it
// goes nowhere else: no brain, no other device, no encrypted copy, no widget and no search. Listed in What Inglenook
// knows, with Clear (rule 6).

/// One of an event's alerts, as it can be written down.
public enum KeptAlarm: Codable, Sendable, Equatable {
    /// This many seconds before it starts. Less than nothing is after.
    case before(seconds: Double)
    case at(Date)
    /// On getting to a place, or on leaving it.
    case place(name: String, latitude: Double, longitude: Double, radius: Double, arriving: Bool)
    /// One that can't be written down, or that a newer version kept.
    case unknown
}

/// Where an event was, when it was picked from Maps.
public struct KeptPlaceOnMap: Codable, Sendable, Equatable {
    public var name: String
    public var latitude: Double
    public var longitude: Double
    public var radius: Double

    public init(name: String, latitude: Double, longitude: Double, radius: Double) {
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.radius = radius
    }
}

/// An event as it was just before it was deleted: everything iOS shows of it that can be put back.
public struct DeletedEvent: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var title: String
    public var calendarID: String
    public var calendarName: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    /// The event's own time zone. Nil for one that is at the same time of day wherever you are.
    public var timeZoneID: String?
    /// The device's time zone as it was deleted, which an all-day event's days are counted in.
    public var readInZoneID: String
    public var location: String?
    public var place: KeptPlaceOnMap?
    public var notes: String?
    public var url: String?
    public var alarms: [KeptAlarm]
    /// Free or busy, as EventKit numbers it.
    public var availability: Int
    public var hadGuests: Bool
    public var wasOneOfSeries: Bool
    /// Who it was for, where that was chosen in Inglenook (`EventOwners`).
    public var ownerProfile: FamilyProfile.ID?
    public var deletedAt: Date

    public init(id: UUID = UUID(), title: String, calendarID: String, calendarName: String, start: Date, end: Date, isAllDay: Bool = false,
                timeZoneID: String? = nil, readInZoneID: String = TimeZone.current.identifier, location: String? = nil, place: KeptPlaceOnMap? = nil,
                notes: String? = nil, url: String? = nil, alarms: [KeptAlarm] = [], availability: Int = -1, hadGuests: Bool = false,
                wasOneOfSeries: Bool = false, ownerProfile: FamilyProfile.ID? = nil, deletedAt: Date = Date()) {
        self.id = id
        self.title = title
        self.calendarID = calendarID
        self.calendarName = calendarName
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.timeZoneID = timeZoneID
        self.readInZoneID = readInZoneID
        self.location = location
        self.place = place
        self.notes = notes
        self.url = url
        self.alarms = alarms
        self.availability = availability
        self.hadGuests = hadGuests
        self.wasOneOfSeries = wasOneOfSeries
        self.ownerProfile = ownerProfile
        self.deletedAt = deletedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, title, calendarID, calendarName, start, end, isAllDay, timeZoneID, readInZoneID, location, place, notes, url, alarms, availability
        case hadGuests, wasOneOfSeries, ownerProfile, deletedAt
    }

    /// Only what it can't be put back without has to be there.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        calendarID = try c.decode(String.self, forKey: .calendarID)
        start = try c.decode(Date.self, forKey: .start)
        end = try c.decode(Date.self, forKey: .end)
        deletedAt = try c.decode(Date.self, forKey: .deletedAt)
        calendarName = (try? c.decodeIfPresent(String.self, forKey: .calendarName)) ?? ""
        isAllDay = (try? c.decodeIfPresent(Bool.self, forKey: .isAllDay)) ?? false
        timeZoneID = try? c.decodeIfPresent(String.self, forKey: .timeZoneID)
        readInZoneID = (try? c.decodeIfPresent(String.self, forKey: .readInZoneID)) ?? TimeZone.current.identifier
        location = try? c.decodeIfPresent(String.self, forKey: .location)
        place = try? c.decodeIfPresent(KeptPlaceOnMap.self, forKey: .place)
        notes = try? c.decodeIfPresent(String.self, forKey: .notes)
        url = try? c.decodeIfPresent(String.self, forKey: .url)
        alarms = ((try? c.decodeIfPresent([Lenient<KeptAlarm>].self, forKey: .alarms)) ?? []).map { $0.value ?? .unknown }
        availability = (try? c.decodeIfPresent(Int.self, forKey: .availability)) ?? -1
        hadGuests = (try? c.decodeIfPresent(Bool.self, forKey: .hadGuests)) ?? false
        wasOneOfSeries = (try? c.decodeIfPresent(Bool.self, forKey: .wasOneOfSeries)) ?? false
        ownerProfile = try? c.decodeIfPresent(UUID.self, forKey: .ownerProfile)
    }

    /// When it is, here and now. An all-day event keeps its days, and one with no time zone its time of day, when the
    /// device has gone to another time zone since.
    public func times(in zone: TimeZone = .current) -> (start: Date, end: Date) {
        guard isAllDay || timeZoneID == nil, let then = TimeZone(identifier: readInZoneID), then != zone else { return (start, end) }
        func moved(_ date: Date) -> Date {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = then
            var parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            parts.timeZone = nil
            calendar.timeZone = zone
            return calendar.date(from: parts) ?? date
        }
        return (moved(start), moved(end))
    }
}

public struct DeletedEvents: Codable, Sendable, Equatable {
    public static let empty = DeletedEvents()
    public static let days = 30
    /// The most kept. Past it the ones deleted longest ago go first.
    public static let most = 500

    /// In the order they were deleted, so a clock put back changes nothing.
    public private(set) var items: [DeletedEvent] = []

    public init() {}

    enum CodingKeys: String, CodingKey { case items }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = ((try? c.decodeIfPresent([Lenient<DeletedEvent>].self, forKey: .items)) ?? []).compactMap(\.value)
    }

    public var newestFirst: [DeletedEvent] { items.reversed() }

    public subscript(_ id: DeletedEvent.ID) -> DeletedEvent? { items.first { $0.id == id } }

    public mutating func keep(_ event: DeletedEvent) {
        items.removeAll { $0.id == event.id }
        items.append(event)
        if items.count > Self.most { items.removeFirst(items.count - Self.most) }
    }

    public mutating func remove(_ id: DeletedEvent.ID) { items.removeAll { $0.id == id } }

    public mutating func clear() { items = [] }

    /// Takes out those whose time is up. One deleted later than now, after the clock was put back, is counted from now,
    /// so it can't stay for ever.
    public mutating func tidy(now: Date, calendar: Calendar = .current) {
        for index in items.indices where items[index].deletedAt > now { items[index].deletedAt = now }
        items.removeAll { Self.goes($0, calendar: calendar) <= now }
    }

    public static func goes(_ event: DeletedEvent, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: days, to: event.deletedAt) ?? event.deletedAt.addingTimeInterval(Double(days) * 24 * 60 * 60)
    }

    // MARK: What it says

    public static let known = "Events deleted in Inglenook, kept for \(days) days so you can put them back. No AI sees them. An event deleted in another app isn't here."
    public static let noCopy = "Inglenook couldn't keep a copy, so this can't be put back."
    public static let guestsLost = "Its guests can't be put back, and nobody is invited again."
    public static let repeatLost = "It comes back as one event, not as part of the repeat."
    public static let alertLost = "One of its alerts can't be put back."
    /// Said of every event: EventKit has no way to tell whether there was one.
    public static let fileLost = "If a file was attached, it can't be put back: iOS doesn't show Inglenook files."

    /// What won't come back with it.
    public static func lostLines(for event: DeletedEvent) -> [String] {
        var lines: [String] = []
        if event.hadGuests { lines.append(guestsLost) }
        if event.wasOneOfSeries { lines.append(repeatLost) }
        if event.alarms.contains(.unknown) { lines.append(alertLost) }
        lines.append(fileLost)
        return lines
    }

    /// Said in the question before a delete.
    /// - Parameters:
    ///   - copies: each event that may go, as it would be kept.
    ///   - canKeep: false where a copy couldn't be taken or saved.
    public static func question(_ copies: [DeletedEvent], canKeep: Bool) -> String {
        guard canKeep, !copies.isEmpty else { return noCopy }
        let isOneOfSeries = copies.contains(where: \.wasOneOfSeries)
        var lines = [copies.count > 1 ? "What you delete goes to Recently deleted for \(days) days."
            : isOneOfSeries ? "Only this one goes to Recently deleted, for \(days) days." : "It goes to Recently deleted for \(days) days."]
        for line in copies.flatMap(lostLines) where !lines.contains(line) { lines.append(line) }
        return lines.joined(separator: " ")
    }

    /// The same for several chosen at once in Tidy.
    public static func question(count: Int, canKeep: Bool) -> String {
        guard canKeep else { return "Inglenook couldn't keep a copy, so \(count == 1 ? "it" : "they") can't be put back." }
        let which = count == 1 ? "It goes" : count > most ? "The last \(most) go" : "They go"
        return "\(which) to Recently deleted for \(days) days, without \(count == 1 ? "its" : "their") guests or files."
    }

    /// What was deleted, with where it is now: "Deleted Dentist. It's in Recently deleted for 30 days."
    /// - Parameters:
    ///   - kept: how many of them can be put back.
    ///   - asked: how many would be, had every copy been saved. None for a plain event Inglenook made, which isn't kept.
    public static func said(_ words: String, kept: Int, of asked: Int) -> String {
        guard asked > 0 else { return words }
        let first = words.last.map { ".!?".contains($0) } == true ? words : words + "."
        if kept == 0 { return first + " Inglenook couldn't keep a copy, so \(asked == 1 ? "it" : "they") can't be put back later." }
        if kept < asked { return first + " \(kept) of them \(kept == 1 ? "is" : "are") in Recently deleted for \(days) days." }
        return first + (asked == 1 ? " It's" : " They're") + " in Recently deleted for \(days) days."
    }
}
