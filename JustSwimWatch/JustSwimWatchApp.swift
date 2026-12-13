import AppIntents
import SwiftUI

@main
struct JustSwimWatchApp: App {
    @State private var store: WatchWorkoutStore

    init() {
        let store = WatchWorkoutStore()
        _store = State(initialValue: store)
        AppDependencyManager.shared.add(dependency: store)
    }

    var body: some Scene {
        WindowGroup {
            rootContent
                .overlay {
                    if let countdown = store.setStartCountdown {
                        SetStartCountdownView(countdown: countdown)
                    }
                }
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
