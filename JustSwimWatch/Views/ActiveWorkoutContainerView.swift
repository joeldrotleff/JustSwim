import SwiftUI

struct ActiveWorkoutContainerView: View {
    @State private var horizontalTab = 1
    @State private var verticalTab = 0

    var body: some View {
        TabView(selection: $horizontalTab) {
            WorkoutControlsView()
                .tag(0)

            TabView(selection: $verticalTab) {
                SwimMetricsView()
                    .tag(0)

                SetListView()
                    .tag(1)

                HeartRateZonesView()
                    .tag(2)
            }
            .tabViewStyle(.verticalPage)
            .tag(1)
        }
        .tabViewStyle(.page(indexDisplayMode: .automatic))
        .background(.black)
    }
}
