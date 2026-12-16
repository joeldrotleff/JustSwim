import SwiftUI

struct WatchRootView<ActiveWorkout: View>: View {
    @Environment(WorkoutStore.self) private var store
    @ViewBuilder let activeWorkout: () -> ActiveWorkout

    var body: some View {
        Group {
            if store.isWorkoutActive {
                activeWorkout()
            } else if store.isEndingWorkout {
                ProgressView("Saving Workout")
                    .tint(SwimPalette.workoutGreen)
            } else if let record = store.lastEndedWorkout {
                WorkoutSummaryView(record: record)
            } else {
                SwimStartView()
            }
        }
        .overlay {
            if let countdown = store.setStartCountdown {
                SetStartCountdownView(countdown: countdown)
            }
        }
    }
}
