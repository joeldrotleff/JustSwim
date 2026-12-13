import SwiftUI
import SwimCore

struct VirtualSwimmerView: View {
    @Environment(PhoneAppStore.self) private var store

    @State private var debugModeToggle = false
    @State private var selectedStroke: SwimStrokeStyle = .freestyle
    @State private var simulatedHeartRate: Double = 148
    @State private var simulatedTapPeakG: Double = 4.6

    var body: some View {
        NavigationStack {
            List {
                modeAndConnectionSection
                liveWatchMirrorSection
                if store.settings.isDebugModeEnabled {
                    workoutControlsSection
                    swimEventsSection
                    heartRateSection
                    scenariosSection
                }
            }
            .navigationTitle("Virtual Swimmer")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        store.requestWatchState()
                    } label: {
                        Label("Sync Watch", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
            }
            .onAppear {
                debugModeToggle = store.settings.isDebugModeEnabled
            }
            .onChange(of: store.settings.isDebugModeEnabled) { _, newValue in
                if debugModeToggle != newValue {
                    debugModeToggle = newValue
                }
            }
        }
    }

    private var modeAndConnectionSection: some View {
        Section {
            Toggle(isOn: $debugModeToggle) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Debug Mode")
                        .font(.headline)
                    Text("Puts both iPhone and Watch into simulated swim mode without saving to Apple Health.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(.orange)
            .disabled(store.isWatchWorkoutActive)
            .onChange(of: debugModeToggle) { _, newValue in
                if newValue != store.settings.isDebugModeEnabled {
                    store.setDebugMode(newValue)
                }
            }

            HStack {
                Label(
                    store.isWatchReachable ? "Watch Connected" : "Watch Not Reachable",
                    systemImage: store.isWatchReachable ? "applewatch.radiowaves.left.and.right" : "applewatch.slash"
                )
                .foregroundStyle(store.isWatchReachable ? .green : .secondary)

                Spacer()

                if let snapshot = store.watchSnapshot {
                    Text(snapshot.isDebugModeEnabled ? "Watch: Debug" : "Watch: Live")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            (snapshot.isDebugModeEnabled ? Color.orange : Color.cyan).opacity(0.18),
                            in: Capsule()
                        )
                        .foregroundStyle(snapshot.isDebugModeEnabled ? .orange : .cyan)
                }
            }

            if let feedback = store.lastCommandFeedback {
                Text(feedback)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } footer: {
            if store.isWatchWorkoutActive {
                Text("End the active Watch workout before changing Debug Mode.")
            }
        }
    }

    private var liveWatchMirrorSection: some View {
        Section("Live Watch State") {
            if let snapshot = store.watchSnapshot {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(SwimFormatting.formatElapsedTime(snapshot.elapsed))
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .monospacedDigit()

                        Spacer()

                        Text(phaseLabel(snapshot))
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(phaseColor(snapshot).opacity(0.2), in: Capsule())
                            .foregroundStyle(phaseColor(snapshot))
                    }

                    HStack(spacing: 16) {
                        metricChip(
                            title: "Distance",
                            value: SwimFormatting.formatDistance(snapshot.totalDistance, unit: snapshot.pool.unit)
                        )
                        metricChip(title: "Laps", value: "\(snapshot.totalLaps)")
                        metricChip(
                            title: "Heart Rate",
                            value: snapshot.currentHeartRate.map { "\(Int($0.rounded())) bpm" } ?? "--"
                        )
                        metricChip(title: "Accel", value: "\(snapshot.recordedSampleCount)")
                    }

                    if let lastSet = snapshot.lastSet {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Last Set · Apple \(SwimFormatting.formatSignedDelta(lastSet.appleDurationDelta))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(SwimFormatting.formatPaceWithUnit(lastSet.pacePer100, unit: lastSet.poolUnit))
                                    .font(.title3.weight(.bold).monospacedDigit())
                                    .foregroundStyle(.cyan)
                            }
                            Spacer()
                            if let best = snapshot.bestPacePer100 {
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("Best Pace")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(SwimFormatting.formatPaceWithUnit(best, unit: lastSet.poolUnit))
                                        .font(.subheadline.weight(.bold).monospacedDigit())
                                        .foregroundStyle(.green)
                                }
                            }
                        }

                        if lastSet.usedFallbackEndTime {
                            Label("Fallback used: Tap not detected", systemImage: "exclamationmark.triangle.fill")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.orange)
                        }
                    }
                }
                .padding(.vertical, 4)
            } else {
                Text("Launch JustSwim on your paired Watch simulator or Apple Watch to view live state.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var workoutControlsSection: some View {
        Section("Workout Session") {
            HStack(spacing: 8) {
                Button {
                    store.sendCommand(.startWorkout, label: "Start Workout")
                } label: {
                    Label("Start", systemImage: "play.fill")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .tint(.green)

                Button {
                    let isPaused = store.watchSnapshot?.isPaused ?? false
                    store.sendCommand(
                        isPaused ? .resumeWorkout : .pauseWorkout,
                        label: isPaused ? "Resume" : "Pause"
                    )
                } label: {
                    Label((store.watchSnapshot?.isPaused ?? false) ? "Resume" : "Pause", systemImage: "pause.fill")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(role: .destructive) {
                    store.sendCommand(.endWorkout, label: "End Workout")
                } label: {
                    Label("End", systemImage: "stop.fill")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            HStack(spacing: 8) {
                Text("Jump Clock")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("To -4s") {
                    let current = store.watchSnapshot?.elapsed ?? 0
                    let nextMark = max(15.0, ceil((current + 4.1) / 15.0) * 15.0)
                    let delta = max(1.0, nextMark - 4.0 - current)
                    store.sendCommand(.advanceClock(seconds: delta), label: "Jump to -4s")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                ForEach([15.0, 28.0], id: \.self) { seconds in
                    Button("+\(Int(seconds))s") {
                        store.sendCommand(.advanceClock(seconds: seconds), label: "+\(Int(seconds))s")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    private var swimEventsSection: some View {
        Section("Simulate Swim Events") {
            Picker("Stroke", selection: $selectedStroke) {
                ForEach([SwimStrokeStyle.freestyle, .backstroke, .breaststroke, .butterfly], id: \.self) { stroke in
                    Text(stroke.displayName).tag(stroke)
                }
            }

            Button {
                store.sendCommand(.pushOff, label: "Push Off")
            } label: {
                Label("Push Off (Start Set + Accel Clue)", systemImage: "figure.pool.swim")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.borderedProminent)
            .tint(.cyan)

            Button {
                store.sendCommand(.completeLap(stroke: selectedStroke), label: "Complete Lap")
            } label: {
                Label(
                    "Complete Lap (+\(store.settings.pool.displayTitle))",
                    systemImage: "arrow.uturn.left.circle.fill"
                )
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.bordered)

            VStack(alignment: .leading, spacing: 6) {
                Button {
                    store.sendCommand(.tapWall(peakAcceleration: simulatedTapPeakG), label: "Tap Wall")
                } label: {
                    Label(
                        String(format: "Tap Wall (%.1fg spike)", simulatedTapPeakG),
                        systemImage: "hand.tap.fill"
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)

                Slider(value: $simulatedTapPeakG, in: 1.5 ... 6.5, step: 0.1)
                Text(String(format: "Spike: %.1fg (threshold: %.1fg)", simulatedTapPeakG, store.settings.tapAccelerationThreshold))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Button {
                store.sendCommand(.pressActionButton, label: "Action Button (Start Set)")
            } label: {
                Label("Press Action Button (3-2-1 Set Start)", systemImage: "button.angledtop.vertical.left.press.fill")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)

            Button {
                store.sendCommand(.pressSideButtonsEndSet, label: "Side Buttons (End Set)")
            } label: {
                Label("Press Side Buttons (End Set -> Nearest Tap)", systemImage: "button.vertical.right.press.fill")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.borderedProminent)
            .tint(.yellow)

            Button {
                store.sendCommand(.appleEndSet, label: "Apple Ends Set")
            } label: {
                Label("Apple Auto Set Ends (Finalize Set)", systemImage: "checkmark.circle.fill")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.borderedProminent)
            .tint(.indigo)
        }
    }

    private var heartRateSection: some View {
        Section("Simulated Heart Rate") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("\(Int(simulatedHeartRate)) BPM")
                        .font(.headline.monospacedDigit())
                    Spacer()
                    Button("Apply") {
                        store.sendCommand(.setHeartRate(simulatedHeartRate), label: "HR \(Int(simulatedHeartRate))")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Slider(value: $simulatedHeartRate, in: 80 ... 195, step: 1) { _ in
                    store.sendCommand(.setHeartRate(simulatedHeartRate), label: "HR \(Int(simulatedHeartRate))")
                }
            }
        }
    }

    private var scenariosSection: some View {
        Section("Scripted Scenarios") {
            ForEach(VirtualSwimmerScenario.allCases) { scenario in
                Button {
                    store.sendCommand(.runScenario(scenario), label: scenario.title)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(scenario.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(scenario.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private func metricChip(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
        }
    }

    private func phaseLabel(_ snapshot: WatchLiveSnapshot) -> String {
        if snapshot.isPaused { return "PAUSED" }
        switch snapshot.phaseKind {
        case .idle: return "IDLE"
        case .ready: return "READY"
        case .swimming: return "SWIMMING"
        case .calculating: return "CALCULATING..."
        case .resting: return "RESTING"
        }
    }

    private func phaseColor(_ snapshot: WatchLiveSnapshot) -> Color {
        if snapshot.isPaused { return .yellow }
        switch snapshot.phaseKind {
        case .idle: return .secondary
        case .ready: return .secondary
        case .swimming: return .cyan
        case .calculating: return .orange
        case .resting: return .green
        }
    }
}
