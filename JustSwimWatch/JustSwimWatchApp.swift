import AppIntents
import SwiftUI

@main
struct JustSwimWatchApp: App {
    @State private var store: WorkoutStore

    init() {
        let store = WorkoutStore(device: WatchDevice())
        _store = State(initialValue: store)
        AppDependencyManager.shared.add(dependency: store)
    }

    var body: some Scene {
        WindowGroup {
            WatchRootView {
                ActiveWorkoutContainerView()
            }
            .environment(store)
        }
    }
}
