import InglenookCore
import SwiftUI

/// Food tracking, in Everyday: photos of what you've eaten, for the adult whose device this is, and what each person
/// follows in the meals you plan. What Inglenook may read from Apple Health is in Settings, Your Apple Health.
struct FoodTrackingView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let followed = model.trackedPeople.count
        Form {
            Section {
                NavigationLink { FoodPhotosView() } label: {
                    PlaceRow("Food photos", value: model.foodPhotosOn ? "On" : "Off", systemImage: "camera")
                }
                .accessibilityIdentifier("health-food-photos")
            }
            .lookRows()

            Section {
                if followed > 0 {
                    NavigationLink { TrackingWeekView(days: MealDay.week(of: Date(), calendar: .current)) } label: {
                        PlaceRow(TrackingWeekView.title, systemImage: "chart.bar")
                    }
                    .accessibilityIdentifier("health-tracking-week")
                }
                NavigationLink { TrackingSettingsView() } label: {
                    PlaceRow(TrackingSettingsView.title, value: followed == 0 ? "Off" : followed == 1 ? "1 person" : "\(followed) people", systemImage: "person.2")
                }
                .accessibilityIdentifier("health-tracking")
            } footer: {
                FooterText("Variety, vitamins or figures, from the meals you plan.")
            }
            .lookRows()
        }
        .pushedTitle("Food tracking")
        .lookPage()
    }
}
