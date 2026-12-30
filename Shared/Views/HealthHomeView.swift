import InglenookCore
import SwiftUI

/// Health, in Family: your steps, your plan and what you've eaten, for the adult whose device this is, and what each
/// person follows in their meals. What Inglenook may read from Apple Health is in You, Health.
struct HealthHomeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let followed = model.trackedPeople.count
        Form {
            #if os(iOS)
            Section {
                NavigationLink { MovementView() } label: {
                    PlaceRow("Steps and standing", value: model.stepsOn || model.standingOn ? "On" : "Off", systemImage: "shoeprints.fill")
                }
                .accessibilityIdentifier("health-steps")
                NavigationLink { HealthPlanView() } label: {
                    PlaceRow("Health plan", value: !model.planOn ? "Off" : model.vault.healthPlan.paused ? "Paused" : "On", systemImage: "heart.text.square")
                }
                .accessibilityIdentifier("health-plan")
            } footer: {
                FooterText("For you, on this device only.")
            }
            .lookRows()
            #endif

            Section {
                NavigationLink { FoodPhotosView() } label: {
                    PlaceRow("Food photos", value: model.foodPhotosOn ? "On" : "Off", systemImage: "camera")
                }
                .accessibilityIdentifier("health-food-photos")
            } footer: {
                FooterText("What is on your plate, from a photo.")
            }
            .lookRows()

            Section {
                if followed > 0 {
                    NavigationLink { TrackingWeekView(days: MealDay.week(of: Date(), calendar: .current)) } label: {
                        PlaceRow("Tracking for this week", systemImage: "chart.bar")
                    }
                    .accessibilityIdentifier("health-tracking-week")
                }
                NavigationLink { TrackingSettingsView() } label: {
                    PlaceRow("What each person tracks", value: followed == 0 ? "Off" : followed == 1 ? "1 person" : "\(followed) people", systemImage: "person.2")
                }
                .accessibilityIdentifier("health-tracking")
            } footer: {
                FooterText("Variety, vitamins or figures, from the meals you plan. Off for everyone until switched on.")
            }
            .lookRows()
        }
        .pushedTitle("Health")
        .lookPage()
    }
}
