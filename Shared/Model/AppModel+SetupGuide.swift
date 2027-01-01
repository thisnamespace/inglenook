import Foundation
import InglenookCore

// What a guide filled in, put to use once it has been looked over. What is asked and filled in is `SetupGuide.swift`, in
// InglenookCore. No AI is asked anything.

extension AppModel {
    /// The goal, then the week's targets. Returns why not, or nil, and then nothing has changed.
    func useHealthGuide(_ filled: HealthGuide.Filled, request: HealthPlanRequest, looksBack: Bool) async -> String? {
        let mark = openMark
        if let problem = await startHealthPlan(request) { return problem }
        guard stillOpen(mark) else { return nil }
        await setHealthPlan { $0.targets = filled.targets }
        guard stillOpen(mark), looksBack != vault.healthPlan.reviewNudge else { return nil }
        await setPlanNudge(on: looksBack)
        return nil
    }

    /// Makes the plan and starts it. Returns why not, or nil.
    func useWorkoutGuide(_ answers: GuideAnswers, anyApply: Bool?, hasAsked: Bool, reminds: Bool) async -> String? {
        let mark = openMark
        do {
            let book = try WorkoutGuide.started(answers, over: vault.workouts, person: planPerson, anyApply: anyApply, hasAsked: hasAsked,
                                                at: Date(), calendar: .current)
            setWorkouts { $0 = book }
        } catch {
            return error.localizedDescription
        }
        workoutDesk.clear()
        await syncMovement()
        guard stillOpen(mark) else { return nil }
        await setWorkoutReminders { $0.isOn = reminds && !$0.days.isEmpty }
        return nil
    }
}
