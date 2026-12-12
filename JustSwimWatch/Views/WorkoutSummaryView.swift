import SwiftUI
import SwimCore

struct WorkoutSummaryView: View {
    let record: WorkoutDebugRecord
    @Environment(WatchWorkoutStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "figure.pool.swim")
                        .font(.title3)
                        .foregroundStyle(SwimPalette.workoutGreen)
                    Text("Pool Swim")
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                }

                summaryRow(
                    label: "TOTAL TIME",
                    value: SwimFormatting.formatElapsedTime(record.totalElapsed),
                    tint: SwimPalette.workoutYellow
                )

                summaryRow(
                    label: "DISTANCE",
                    value: SwimFormatting.formatDistance(record.totalDistance, unit: record.pool.unit),
                    tint: SwimPalette.poolCyan
                )

                summaryRow(
                    label: "BEST PACE",
                    value: SwimFormatting.formatPaceWithUnit(record.bestPacePer100, unit: record.pool.unit),
                    tint: SwimPalette.workoutGreen
                )

                summaryRow(
                    label: "SETS",
                    value: "\(record.sets.count)",
                    tint: .white
                )

                if let avgHR = record.averageHeartRate {
                    summaryRow(
                        label: "AVG HEART RATE",
                        value: "\(Int(avgHR.rounded())) BPM",
                        tint: SwimPalette.heartRed
                    )
                }

                Button("Done") {
                    store.dismissSummary()
                }
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .buttonStyle(.borderedProminent)
                .tint(SwimPalette.workoutGreen)
                .foregroundStyle(.black)
                .padding(.top, 6)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .background(.black)
    }

    private func summaryRow(label: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 28, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }
}
