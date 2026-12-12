import SwiftUI
import SwimCore

struct WorkoutsListView: View {
    @Environment(PhoneAppStore.self) private var store

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Workouts")
                .navigationDestination(for: UUID.self) { workoutID in
                    if let workout = store.workouts.first(where: { $0.id == workoutID }) {
                        WorkoutDetailView(workout: workout)
                    }
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        if store.workouts.isEmpty {
            ContentUnavailableView(
                "No Workouts Yet",
                systemImage: "figure.pool.swim",
                description: Text("Finish a swim on your Apple Watch or run a Virtual Swimmer workout to inspect set timing and tap logs here.")
            )
        } else {
            List {
                ForEach(store.workouts) { workout in
                    NavigationLink(value: workout.id) {
                        workoutRow(workout)
                    }
                }
                .onDelete(perform: store.deleteWorkouts)
            }
        }
    }

    private func workoutRow(_ workout: WorkoutDebugRecord) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(workout.startedAt, style: .date)
                    .font(.headline)
                if workout.isSimulated {
                    Text("SIMULATED")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.2), in: Capsule())
                        .foregroundStyle(.orange)
                }
                Spacer()
                Text(SwimFormatting.formatElapsedTime(workout.totalElapsed))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 14) {
                Text(SwimFormatting.formatDistance(workout.totalDistance, unit: workout.pool.unit))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.cyan)
                Text("\(workout.sets.count) sets")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let best = workout.bestPacePer100 {
                    Text("Best \(SwimFormatting.formatPaceWithUnit(best, unit: workout.pool.unit))")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.green)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
