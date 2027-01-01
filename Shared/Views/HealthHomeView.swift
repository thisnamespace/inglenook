import InglenookCore
import SwiftUI

/// Health, in Family: your steps, your plan and what you've eaten, for the adult whose device this is, and what each
/// person follows in their meals. What Inglenook may read from Apple Health is in You, Your Apple Health.
struct HealthHomeView: View {
    @Environment(AppModel.self) private var model

    /// A plan with nothing of Apple Health's behind it says so, and not On.
    private var planValue: String {
        if !model.planOn { return "Off" }
        if model.vault.healthPlan.paused { return "Paused" }
        return model.activityOn || model.weightOn ? "On" : "Activity and Weight are off"
    }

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
                    PlaceRow("Health plan", value: planValue, systemImage: "heart.text.square")
                }
                .accessibilityIdentifier("health-plan")
                NavigationLink { WorkoutsView() } label: {
                    PlaceRow("Home workouts", value: model.workoutsOn ? "On" : "Off", systemImage: "dumbbell")
                }
                .accessibilityIdentifier("health-workouts")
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
        .pushedTitle("Health")
        .lookPage()
    }
}
