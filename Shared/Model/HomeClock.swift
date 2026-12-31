import Foundation

/// The time Home goes by: its sentence, its weather, its cards and the day on it. It is the time, but for a UI test that
/// asks for a part of the day with "-InglenookHomeCalm", whose invented day has a clock of its own (`HomeShot`), so that
/// a picture or a test means the same at any hour.
enum HomeClock {
    static var now: Date {
        #if DEBUG
        if let time = HomeShot.time { return time }
        #endif
        return Date()
    }
}
