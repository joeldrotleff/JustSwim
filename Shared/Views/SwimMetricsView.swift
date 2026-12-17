import SwiftUI
import SwimCore

struct SwimMetricsView: View {
    @Environment(WorkoutStore.self) private var store
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topBadgeRow

            Spacer(minLength: 4)

            VStack(alignment: .leading, spacing: -4) {
                elapsedRow

                switch store.engine.phase {
                case let .waitingForLastLap(estimatedSet):
                    restingRows(lastSet: estimatedSet, isEstimate: true)
                case let .resting(lastSet):
                    restingRows(lastSet: lastSet, isEstimate: false)
                case .ready, .swimming:
                    activeSwimRows
                }
            }

            if case let .resting(lastSet) = store.engine.phase, let warning = endWarning(for: lastSet) {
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

    private var topBadgeRow: some View {
        let countdown = store.intervalCountdown

        return HStack(alignment: .center, spacing: 8) {
            DuckBadge(size: 38)

            if countdown.isVisible, !isLuminanceReduced {
                TrafficLightCountdownView(state: countdown)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }

            Spacer(minLength: 4)

            if store.isPaused {
                Text("PAUSED")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(SwimPalette.workoutYellow, in: Capsule())
            }
        }
        .animation(.smooth(duration: 0.2), value: countdown.isVisible)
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
        case .appleFallback: "Apple's set time"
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

            if !isEstimate {
                Text(SwimFormatting.formatSignedDelta(lastSet.correction))
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(SwimPalette.poolCyan)
                    .padding(.top, 3)
            }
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

private struct TrafficLightCountdownView: View {
    let state: IntervalCountdownState

    var body: some View {
        HStack(spacing: 6) {
            TrafficLightsView(litLight: state.litLight, lightSize: 11)

            if state.showsGoText {
                Text("Go!")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(SwimPalette.workoutGreen)
            }
        }
        .accessibilityLabel(state.showsGoText ? "Go" : "Countdown to the next 15 second mark")
    }
}
