import SwiftUI

struct WorkoutPageHeader: View {
    @Environment(WorkoutStore.self) private var store
    var duckSize: CGFloat = 38

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            DuckBadge(size: duckSize)

            Spacer(minLength: 4)

            Text(modeLabel)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(.black)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(modeColor, in: Capsule())
                .contentTransition(.opacity)
        }
        .animation(.smooth(duration: 0.2), value: modeLabel)
    }

    private var modeLabel: String {
        if store.isPaused {
            return "PAUSED"
        }
        return switch store.engine.mode {
        case .swimming: "SWIMMING"
        case .resting: "RESTING"
        }
    }

    private var modeColor: Color {
        if store.isPaused {
            return SwimPalette.workoutYellow
        }
        return switch store.engine.mode {
        case .swimming: SwimPalette.poolCyan
        case .resting: .white
        }
    }
}
