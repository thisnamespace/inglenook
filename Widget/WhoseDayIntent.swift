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

/// Everyone, or one person, a widget can be set to.
struct WidgetPersonEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Person"
    static let defaultQuery = WidgetPersonQuery()

    /// `WidgetPeople.everyoneKey` or `WidgetPeople.key(for:)`, never the name.
    let id: String
    /// Nil for everyone.
    let name: String?

    init(_ option: (key: String, name: String?)) {
        id = option.key
        name = option.name
    }

    var displayRepresentation: DisplayRepresentation {
        if let name {
            DisplayRepresentation(title: "\(name)")
        } else {
            DisplayRepresentation(title: "Everyone")
        }
    }
}

/// Everyone always comes first, so the picker has something to offer before any family is added
/// or below Titles, times and names. A person who has since gone resolves as everyone.
struct WidgetPersonQuery: EntityQuery {
    func entities(for identifiers: [WidgetPersonEntity.ID]) async throws -> [WidgetPersonEntity] {
        let settings = LockScreenStore.load()
        return identifiers.map { WidgetPersonEntity(WidgetPeople.option(forKey: $0, in: settings)) }
    }

    func suggestedEntities() async throws -> [WidgetPersonEntity] {
        WidgetPeople.options(LockScreenStore.load()).map(WidgetPersonEntity.init)
    }

    func defaultResult() async -> WidgetPersonEntity? {
        WidgetPersonEntity((WidgetPeople.everyoneKey, nil))
    }
}
