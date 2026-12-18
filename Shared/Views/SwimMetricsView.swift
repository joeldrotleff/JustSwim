import SwiftUI
import SwimCore

struct SwimMetricsView: View {
    @Environment(WorkoutStore.self) private var store
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WorkoutPageHeader()

            Spacer(minLength: 4)

            VStack(alignment: .leading, spacing: -4) {
                elapsedRow

                if let lastSet = restingSet {
                    restingRows(lastSet: lastSet, isEstimate: store.engine.estimatedSet != nil)
                } else {
                    activeSwimRows
                }
            }

            if store.engine.estimatedSet == nil, let lastSet = restingSet, let warning = endWarning(for: lastSet) {
                Text(warning)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(SwimPalette.warningAmber)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 4)
            } else if let notice = store.statusNotice {
                Text(notice)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 4)
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.black)
        .opacity(isLuminanceReduced ? 0.65 : 1.0)
    }

    private var restingSet: CompletedSwimSet? {
        guard store.engine.mode == .resting else { return nil }
        return store.engine.estimatedSet ?? store.engine.lastCompletedSet
    }

    private var elapsedRow: some View {
        let now = Date.now
        let schedule = WorkoutTimerSchedule(
            workoutClockZero: now.addingTimeInterval(-store.elapsed(at: now)),
            isPaused: store.isPaused
        )
        return TimelineView(schedule) { context in
            elapsedText(
                store.elapsed(at: context.date),
                showsHundredths: context.cadence == .live && !isLuminanceReduced
            )
        }
    }

    private func elapsedText(_ elapsed: TimeInterval, showsHundredths: Bool) -> some View {
        Text(SwimFormatting.formatElapsedTime(elapsed, showsHundredths: showsHundredths))
            .font(.system(size: 36, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(SwimPalette.workoutYellow)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
    }

    private var activeSwimRows: some View {
        VStack(alignment: .leading, spacing: -4) {
            lapsRow

            heartRateRow
        }
    }

    private func endWarning(for set: CompletedSwimSet) -> String? {
        switch set.endResolution {
        case .sideButtonMatchedTap: nil
        case .sideButtonFallback: "Wall touch not found"
        case .appleLastLap, .appleFallback: "Apple's set time"
        }
    }

    private func restingRows(lastSet: CompletedSwimSet, isEstimate: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(SwimFormatting.formatPace(lastSet.pacePer100))
                    .font(.system(size: 40, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(isEstimate ? 0.55 : 1))
                Text("/\(lastSet.poolUnit.paceUnitLabel.uppercased())")
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(isEstimate ? 0.45 : 0.85))
                if isEstimate, !isLuminanceReduced {
                    ProgressView()
                        .tint(SwimPalette.poolCyan)
                        .controlSize(.mini)
                        .accessibilityLabel("Estimate, waiting for the set's last lap")
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(SwimFormatting.formatPace(store.engine.bestPacePer100))
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(SwimPalette.workoutGreen)
                Text("BEST")
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                    .foregroundStyle(SwimPalette.workoutGreen)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)

            Text("\(lastSet.distance) \(lastSet.poolUnit.shortLabel.uppercased()) IN \(SwimFormatting.formatPreciseDuration(lastSet.adjustedDuration))")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(SwimPalette.poolCyan.opacity(isEstimate ? 0.55 : 1))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.top, 3)
        }
        .padding(.top, 2)
    }

    private var heartRateRow: some View {
        HStack(alignment: .center, spacing: 4) {
            Text(formattedHeartRate)
                .font(.system(size: 36, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
            Image(systemName: store.heartRateTracker.currentHeartRate == nil ? "heart" : "heart.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(SwimPalette.heartRed)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }

    private var lapsRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text("\(store.engine.totalLaps)")
                .font(.system(size: 36, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
            Text(store.engine.totalLaps == 1 ? "LAP" : "LAPS")
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }

    private var formattedHeartRate: String {
        guard let bpm = store.heartRateTracker.currentHeartRate else { return "--" }
        return "\(Int(bpm.rounded()))"
    }
}
