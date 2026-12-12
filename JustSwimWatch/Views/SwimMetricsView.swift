import SwiftUI
import SwimCore

struct SwimMetricsView: View {
    @Environment(WatchWorkoutStore.self) private var store
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topBadgeRow

            Spacer(minLength: 4)

            VStack(alignment: .leading, spacing: -4) {
                elapsedRow

                switch store.engine.phase {
                case .calculating:
                    calculatingRows
                case let .resting(lastSet):
                    restingRows(lastSet: lastSet)
                case .ready, .swimming:
                    activeSwimRows
                }
            }

            if case let .resting(lastSet) = store.engine.phase, lastSet.usedFallbackEndTime {
                Text("Tap not detected")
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
            Circle()
                .fill(SwimPalette.workoutBadgeFill)
                .frame(width: 38, height: 38)
                .overlay {
                    Image(systemName: "figure.pool.swim")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(SwimPalette.workoutGreen)
                }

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
        Text(SwimFormatting.formatElapsedTime(store.elapsed))
            .font(.system(size: 36, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(SwimPalette.workoutYellow)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
    }

    private var activeSwimRows: some View {
        VStack(alignment: .leading, spacing: -4) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(currentSetDistance)")
                    .font(.system(size: 36, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                Text(store.pool.unit.shortLabel.uppercased())
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)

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

            heartRateRow
        }
    }

    private var calculatingRows: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(currentSetDistance)")
                    .font(.system(size: 36, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                Text(store.pool.unit.shortLabel.uppercased())
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
            .lineLimit(1)

            HStack(spacing: 8) {
                if !isLuminanceReduced {
                    ProgressView()
                        .tint(SwimPalette.poolCyan)
                        .frame(width: 20, height: 20)
                }
                Text("Calculating...")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(.vertical, 4)

            heartRateRow
        }
    }

    private func restingRows(lastSet: CompletedSwimSet) -> some View {
        let deltaText = SwimFormatting.formatSignedDelta(lastSet.appleDurationDelta)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(SwimFormatting.formatPace(lastSet.pacePer100))
                    .font(.system(size: 40, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                Text("/\(lastSet.poolUnit.paceUnitLabel.uppercased())")
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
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

            HStack(spacing: 5) {
                Text("APPLE")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                Text(deltaText)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(SwimPalette.poolCyan)
            }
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

    private var currentSetDistance: Int {
        store.engine.lapsInCurrentSet * store.pool.length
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
            HStack(spacing: 5) {
                lightDot(color: SwimPalette.heartRed, isLit: state.isRedLit)
                lightDot(color: SwimPalette.workoutYellow, isLit: state.isYellowLit)
                lightDot(color: SwimPalette.workoutGreen, isLit: state.isGreenLit)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.14), in: Capsule())

            if state.showsGoText {
                Text("Go!")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(SwimPalette.workoutGreen)
            }
        }
        .accessibilityLabel(state.showsGoText ? "Go" : "Push-off countdown")
    }

    private func lightDot(color: Color, isLit: Bool) -> some View {
        Circle()
            .fill(isLit ? color : color.opacity(0.24))
            .frame(width: 11, height: 11)
            .shadow(color: isLit ? color.opacity(0.75) : .clear, radius: isLit ? 4 : 0)
            .scaleEffect(isLit ? 1.15 : 1.0)
    }
}
