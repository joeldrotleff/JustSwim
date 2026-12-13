import SwiftUI
import SwimCore

struct SetStartCountdownView: View {
    let countdown: SetStartCountdown

    var body: some View {
        GeometryReader { proxy in
            TrafficLightsView(
                litLight: countdown.litLight,
                lightSize: proxy.size.height / 5.2,
                axis: .vertical,
                litLabel: countdown.label
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(.black)
        .ignoresSafeArea()
        .animation(.snappy(duration: 0.15), value: countdown)
        .accessibilityElement()
        .accessibilityLabel(countdown.isGo ? "Go" : "Set starts in \(countdown.secondsLeft)")
    }
}
