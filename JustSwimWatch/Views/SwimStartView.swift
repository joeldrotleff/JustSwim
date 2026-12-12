import SwiftUI
import SwimCore

struct SwimStartView: View {
    @Environment(WatchWorkoutStore.self) private var store
    @State private var isShowingPoolPicker = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Spacer(minLength: 6)

                VStack(spacing: 4) {
                    Image(systemName: "figure.pool.swim")
                        .font(.system(size: 32, weight: .semibold))
                        .foregroundStyle(SwimPalette.workoutGreen)

                    Text("Pool Swim")
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)

                    Button {
                        isShowingPoolPicker = true
                    } label: {
                        Text(store.pool.displayTitle)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 10)

                Button {
                    store.startWorkout()
                } label: {
                    Circle()
                        .fill(SwimPalette.workoutGreen)
                        .frame(width: 58, height: 58)
                        .overlay {
                            Image(systemName: "play.fill")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundStyle(.black)
                                .offset(x: 2)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Start Pool Swim")
                .padding(.bottom, 6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .containerBackground(for: .navigation) {
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0.0),
                        .init(color: .black, location: 0.35),
                        .init(color: Color(red: 0.08, green: 0.28, blue: 0.05), location: 0.78),
                        .init(color: Color(red: 0.14, green: 0.46, blue: 0.08), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .toolbar {
                if store.isDebugModeEnabled {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            isShowingPoolPicker = true
                        } label: {
                            Image(systemName: "ladybug.fill")
                                .foregroundStyle(SwimPalette.warningAmber)
                        }
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isShowingPoolPicker = true
                    } label: {
                        Image(systemName: "ruler")
                    }
                    .accessibilityLabel("Pool length settings")
                }
            }
            .sheet(isPresented: $isShowingPoolPicker) {
                PoolLengthPickerView()
            }
            .task {
                await store.prepareForRealWorkoutsIfNeeded()
            }
        }
    }
}
