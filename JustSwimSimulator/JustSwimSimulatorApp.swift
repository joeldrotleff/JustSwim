import SwiftUI

@main
struct JustSwimSimulatorApp: App {
    @State private var simulator = SwimSimulator()

    var body: some Scene {
        Window("JustSwim Simulator", id: "simulator") {
            SimulatorView()
                .environment(simulator)
                .environment(simulator.store)
        }
        .windowResizability(.contentSize)
    }
}
