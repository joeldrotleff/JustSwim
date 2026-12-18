import SwiftUI
import SwimCore

struct TrafficLightsView: View {
    let litLight: TrafficLight
    let lightSize: CGFloat
    let litLabel: String

    var body: some View {
        VStack(spacing: lightSize * 0.18) {
            light(.red, color: SwimPalette.heartRed)
            light(.yellow, color: SwimPalette.workoutYellow)
            light(.green, color: SwimPalette.workoutGreen)
        }
        .padding(lightSize * 0.6)
        .background(Color.white.opacity(0.14), in: Capsule())
    }

    private func light(_ light: TrafficLight, color: Color) -> some View {
        let isLit = light == litLight
        return Circle()
            .fill(isLit ? color : color.opacity(0.24))
            .frame(width: lightSize, height: lightSize)
            .shadow(color: isLit ? color.opacity(0.75) : .clear, radius: isLit ? lightSize * 0.36 : 0)
            .scaleEffect(isLit ? 1.12 : 1.0)
            .overlay {
                if isLit {
                    Text(litLabel)
                        .font(.system(size: lightSize * 0.48, weight: .heavy, design: .rounded))
                        .foregroundStyle(.black)
                        .minimumScaleFactor(0.5)
                }
            }
    }
}
