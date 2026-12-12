import SwiftUI

struct WorkoutControlsView: View {
    @Environment(WatchWorkoutStore.self) private var store

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Spacer()
                Text("Pool Swim")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(SwimPalette.workoutGreen)
            }
            .padding(.top, 14)

            HStack(spacing: 10) {
                pillButton(
                    title: "End",
                    systemImage: "xmark",
                    glyphColor: SwimPalette.heartRed,
                    fillColor: SwimPalette.endCapsuleFill
                ) {
                    store.endWorkout()
                }

                pillButton(
                    title: store.isPaused ? "Resume" : "Pause",
                    systemImage: store.isPaused ? "play.fill" : "pause.fill",
                    glyphColor: SwimPalette.workoutYellow,
                    fillColor: SwimPalette.pauseCapsuleFill
                ) {
                    store.togglePause()
                }
            }

            HStack(spacing: 10) {
                pillButton(
                    title: "Lock",
                    systemImage: "drop.fill",
                    glyphColor: SwimPalette.poolCyan,
                    fillColor: SwimPalette.neutralCapsuleFill
                ) {
                    store.toggleWaterLock()
                }

                VStack(spacing: 4) {
                    Capsule()
                        .fill(SwimPalette.neutralCapsuleFill)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .overlay {
                            Text(store.pool.displayTitle)
                                .font(.system(size: 17, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    Text("Pool")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                }
            }

            Spacer(minLength: 8)
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(.black)
    }

    private func pillButton(
        title: String,
        systemImage: String,
        glyphColor: Color,
        fillColor: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Capsule()
                    .fill(fillColor)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .overlay {
                        Image(systemName: systemImage)
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(glyphColor)
                    }
                Text(title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
        .buttonStyle(.plain)
    }
}
