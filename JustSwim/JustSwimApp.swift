import SwiftUI

@main
struct JustSwimApp: App {
    @State private var store = PhoneAppStore()

    var body: some Scene {
        WindowGroup {
            TabView {
                Tab("Simulator", systemImage: "figure.pool.swim") {
                    VirtualSwimmerView()
                }
                Tab("Workouts", systemImage: "list.bullet.clipboard") {
                    WorkoutsListView()
                }
                Tab("Settings", systemImage: "slider.horizontal.3") {
                    SettingsView()
                }
            }
            .environment(store)
            .onOpenURL { url in
                store.handleURL(url)
            }
        }
    }
}
