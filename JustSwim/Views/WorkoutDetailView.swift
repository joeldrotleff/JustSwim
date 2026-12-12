import SwiftUI
import SwimCore

struct WorkoutDetailView: View {
    let workout: WorkoutDebugRecord
    @Environment(PhoneAppStore.self) private var store

    var body: some View {
        List {
            Section("Summary") {
                LabeledContent("Pool", value: workout.pool.displayTitle)
                LabeledContent("Duration", value: SwimFormatting.formatElapsedTime(workout.totalElapsed))
                LabeledContent("Total Distance", value: SwimFormatting.formatDistance(workout.totalDistance, unit: workout.pool.unit))
                LabeledContent("Best Pace", value: SwimFormatting.formatPaceWithUnit(workout.bestPacePer100, unit: workout.pool.unit))
                LabeledContent("Mode", value: workout.isSimulated ? "Simulated (Debug)" : "Live Watch")
                LabeledContent(
                    "Thresholds",
                    value: String(
                        format: "Tap %.1fg · Push %.1fg",
                        workout.settingsSnapshot.tapAccelerationThreshold,
                        workout.settingsSnapshot.pushOffAccelerationThreshold
                    )
                )
            }

            Section("Sets (Apple Raw vs. Adjusted)") {
                if workout.sets.isEmpty {
                    Text("No completed sets recorded.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(workout.sets) { set in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Set \(set.setNumber) · \(SwimFormatting.formatDistance(set.distance, unit: set.poolUnit))")
                                    .font(.headline)
                                Spacer()
                                Text(SwimFormatting.formatPaceWithUnit(set.pacePer100, unit: set.poolUnit))
                                    .font(.headline.monospacedDigit())
                                    .foregroundStyle(.cyan)
                            }

                            HStack {
                                Text("Adjusted:")
                                    .foregroundStyle(.secondary)
                                Text("\(SwimFormatting.formatElapsedTime(set.adjustedStartElapsed)) → \(SwimFormatting.formatElapsedTime(set.adjustedEndElapsed)) (\(SwimFormatting.formatPreciseDuration(set.adjustedDuration)))")
                                    .monospacedDigit()
                            }
                            .font(.caption)

                            HStack {
                                Text("Apple Raw:")
                                    .foregroundStyle(.secondary)
                                Text("\(SwimFormatting.formatElapsedTime(set.appleStartElapsed)) → \(SwimFormatting.formatElapsedTime(set.appleEndElapsed)) (\(SwimFormatting.formatPreciseDuration(set.appleDuration)))")
                                    .monospacedDigit()
                                Spacer()
                                Text("Apple \(SwimFormatting.formatSignedDelta(set.appleDurationDelta))")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(.cyan)
                            }
                            .font(.caption)

                            Text("Start: \(set.startResolution.displayName)" + (set.pushOffClueElapsed.map { " (\(SwimFormatting.formatPreciseDuration($0)))" } ?? ""))
                                .font(.caption2)
                                .foregroundStyle(.secondary)

                            Text("End: \(set.endResolution.displayName)"
                                + (set.explicitEndSignalElapsed.map { " · side btn \(SwimFormatting.formatPreciseDuration($0))" } ?? "")
                                + (set.wallTapElapsed.map { " · tap \(SwimFormatting.formatPreciseDuration($0))" } ?? ""))
                                .font(.caption2)
                                .foregroundStyle(set.usedFallbackEndTime ? .orange : .green)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            Section("Push-Off Candidates (\(workout.pushOffCandidates.count))") {
                if workout.pushOffCandidates.isEmpty {
                    Text("No push-off spikes recorded.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(workout.pushOffCandidates) { candidate in
                        HStack {
                            Text(SwimFormatting.formatPreciseDuration(candidate.elapsed))
                                .monospacedDigit()
                            Spacer()
                            Text(String(format: "%.2fg / %.1fg", candidate.peakAcceleration, candidate.thresholdUsed))
                                .font(.caption.monospacedDigit())
                            Text(candidate.accepted ? "Accepted" : "Rejected")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(candidate.accepted ? .cyan : .secondary)
                        }
                    }
                }
            }

            Section("Wall Tap Candidates (\(workout.wallTapCandidates.count))") {
                if workout.wallTapCandidates.isEmpty {
                    Text("No wall tap spikes recorded.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(workout.wallTapCandidates) { candidate in
                        HStack {
                            Text(SwimFormatting.formatPreciseDuration(candidate.elapsed))
                                .monospacedDigit()
                            Spacer()
                            Text(String(format: "%.2fg / %.1fg", candidate.peakAcceleration, candidate.thresholdUsed))
                                .font(.caption.monospacedDigit())
                            Text(candidate.accepted ? "Accepted" : "Rejected")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(candidate.accepted ? .green : .secondary)
                        }
                    }
                }
            }

            Section("Raw HealthKit / Swim Events (\(workout.rawEvents.count))") {
                ForEach(workout.rawEvents) { event in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(event.kind.rawValue.uppercased())
                                .font(.caption.weight(.bold))
                            Spacer()
                            Text("\(SwimFormatting.formatPreciseDuration(event.startElapsed)) → \(SwimFormatting.formatPreciseDuration(event.endElapsed))")
                                .font(.caption.monospacedDigit())
                        }
                        Text("Reported at \(SwimFormatting.formatPreciseDuration(event.recordedAtElapsed))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Accelerometer Data & Export") {
                LabeledContent("Recorded Samples", value: "\(workout.recordedSampleCount)")
                LabeledContent("Full CSV Synced", value: store.hasSavedSensorCSV(for: workout) ? "Yes" : "Preview Only")
                if let csvURL = store.sensorCSVExportURL(for: workout) {
                    ShareLink(item: csvURL) {
                        Label("Export Accelerometer CSV", systemImage: "waveform.path.ecg")
                    }
                }
                if let url = store.exportURL(for: workout) {
                    ShareLink(item: url) {
                        Label("Export Full Workout Debug Log (JSON)", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
        .navigationTitle("Workout Detail")
        .navigationBarTitleDisplayMode(.inline)
    }
}
