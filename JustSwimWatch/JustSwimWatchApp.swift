import SwiftUI

@main
struct JustSwimWatchApp: App {
    @State private var store = WatchWorkoutStore()

    var body: some Scene {
        WindowGroup {
            rootContent
                .environment(store)
        }
    }

    @ViewBuilder
    private var rootContent: some View {
        if store.isWorkoutActive {
            ActiveWorkoutContainerView()
        } else if let record = store.lastEndedWorkout {
            WorkoutSummaryView(record: record)
        } else {
            SwimStartView()
        }
    }
}
