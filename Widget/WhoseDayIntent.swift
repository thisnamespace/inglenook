import AppIntents
import InglenookCore
import WidgetKit

/// Edit widget, Whose day: everyone, or one person. Several widgets, each set to someone, stacked
/// in a Smart Stack, swipe from one person's day to the next.
///
/// The people come from the lock-screen settings, so only at Titles, times and names. iOS keeps
/// the choice as `WidgetPeople.key(for:)`, a hash, never the name.
struct WhoseDayIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Whose day"
    static let description = IntentDescription("Show everyone, or one person's day. Stack a few to swipe between people.")

    @Parameter(title: "Whose day")
    var person: WidgetPersonEntity?

    init() {}

    init(person: WidgetPersonEntity?) {
        self.person = person
    }
}

/// One person a widget can be set to.
struct WidgetPersonEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Person"
    static let defaultQuery = WidgetPersonQuery()

    /// `WidgetPeople.key(for:)`, not the name.
    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct WidgetPersonQuery: EntityQuery {
    func entities(for identifiers: [WidgetPersonEntity.ID]) async throws -> [WidgetPersonEntity] {
        let settings = LockScreenStore.load()
        return identifiers.compactMap { key in
            WidgetPeople.person(forKey: key, in: settings).map { WidgetPersonEntity(id: key, name: $0) }
        }
    }

    func suggestedEntities() async throws -> [WidgetPersonEntity] {
        WidgetPeople.choices(LockScreenStore.load()).map { WidgetPersonEntity(id: WidgetPeople.key(for: $0), name: $0) }
    }
}
