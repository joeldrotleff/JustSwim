import SwiftUI
import SwimCore

struct SwimStartView: View {
    @Environment(WorkoutStore.self) private var store
    @State private var isShowingPoolPicker = false

    var body: some View {
        ZStack {
            Color.black

            VStack(spacing: 0) {
                Spacer(minLength: 0)
                SwimmingDuckView(duckWidth: 78, waterHeight: 100, waveHeight: 6)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Pool Swim")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(SwimPalette.workoutGreen)

                Button {
                    isShowingPoolPicker = true
                } label: {
                    HStack(spacing: 4) {
                        Text(store.pool.displayTitle)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.75))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Pool length: \(store.pool.displayTitle)")
            }
            .padding(.top, 13)
            .padding(.leading, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Button {
                store.startWorkout()
            } label: {
                Circle()
                    .fill(SwimPalette.workoutGreen)
                    .frame(width: 54, height: 54)
                    .overlay {
                        Image(systemName: "play.fill")
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(.black)
                            .offset(x: 2)
                    }
                    .shadow(color: .black.opacity(0.3), radius: 6, y: 3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Start Pool Swim")
            .padding(.bottom, 20)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .ignoresSafeArea()
        .sheet(isPresented: $isShowingPoolPicker) {
            PoolLengthPickerView()
        }
        .task {
            await store.prepare()
        }
    }
}
