import SwiftUI
import SwimCore

struct SimulatorView: View {
    @Environment(SwimSimulator.self) private var simulator

    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            VirtualWatchColumn()
            SwimControlsColumn()
        }
        .padding(28)
        .fixedSize()
    }
}

private enum WatchPage: String, CaseIterable, Identifiable {
    case controls = "Controls"
    case metrics = "Metrics"
    case heartRate = "Heart Rate"

    var id: String { rawValue }
}

private struct VirtualWatchColumn: View {
    @Environment(SwimSimulator.self) private var simulator
    @State private var page = WatchPage.metrics
    @State private var isAlwaysOn = false

    private let screenSize = CGSize(width: 208, height: 248)
    private let appScreenSafeArea = EdgeInsets(top: 53, leading: 2, bottom: 36, trailing: 2)
    private let workoutPageSafeArea = EdgeInsets(top: 34.25, leading: 2, bottom: 17.25, trailing: 2)
    private let scale: CGFloat = 1.5

    var body: some View {
        VStack(spacing: 16) {
            watchScreen
                .scaleEffect(scale)
                .frame(width: screenSize.width * scale, height: screenSize.height * scale)
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 62, style: .continuous)
                        .fill(LinearGradient(colors: [Color(white: 0.2), Color(white: 0.07)], startPoint: .topLeading, endPoint: .bottomTrailing))
                )

            Picker("Page", selection: $page) {
                ForEach(WatchPage.allCases) { page in
                    Text(page.rawValue).tag(page)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(!simulator.store.isWorkoutActive)

            Toggle("Always-on display", isOn: $isAlwaysOn)

            WatchOutputList()
        }
        .frame(width: screenSize.width * scale + 28)
        .onChange(of: simulator.store.isWorkoutActive) { _, isActive in
            if isActive {
                page = .metrics
            }
        }
    }

    private var watchScreen: some View {
        WatchRootView {
            switch page {
            case .controls: WorkoutControlsView()
            case .metrics: SwimMetricsView()
            case .heartRate: HeartRateZonesView()
            }
        }
        .safeAreaPadding(simulator.store.isWorkoutActive ? workoutPageSafeArea : appScreenSafeArea)
        .overlay(alignment: .topTrailing) {
            if simulator.store.setStartCountdown == nil {
                WatchStatusBarClock()
            }
        }
        .frame(width: screenSize.width, height: screenSize.height)
        .background(.black)
        .clipShape(RoundedRectangle(cornerRadius: 40, style: .continuous))
        .environment(\.isLuminanceReduced, isAlwaysOn)
        .environment(\.colorScheme, .dark)
    }
}

private struct WatchStatusBarClock: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            Text(context.date, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                .font(.system(size: 16, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.top, 13)
                .padding(.trailing, 17)
        }
    }
}

private struct WatchOutputList: View {
    @Environment(SwimSimulator.self) private var simulator

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Watch output")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if simulator.watch.outputs.isEmpty {
                Text("Haptics and Water Lock show here")
                    .foregroundStyle(.tertiary)
            }
            ForEach(simulator.watch.outputs) { output in
                HStack {
                    Text(SwimFormatting.formatElapsedTime(output.elapsed))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Text(output.text)
                }
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SwimControlsColumn: View {
    @Environment(SwimSimulator.self) private var simulator

    var body: some View {
        @Bindable var simulator = simulator
        @Bindable var watch = simulator.watch
        let isActive = simulator.store.isWorkoutActive

        VStack(alignment: .leading, spacing: 22) {
            section("Swim") {
                actionButton("Action button (3-2-1)", key: "a", systemImage: "button.angledtop.vertical.left.press.fill") {
                    simulator.pressActionButton()
                }
                actionButton("Push off", key: "p", systemImage: "figure.pool.swim") {
                    simulator.pushOff()
                }
                HStack {
                    actionButton("Swim a lap", key: "l", systemImage: "arrow.uturn.left") {
                        simulator.swimLap()
                    }
                    .disabled(!isActive)
                    Stepper("\(Int(simulator.lapSeconds)) s", value: $simulator.lapSeconds, in: 10 ... 90, step: 1)
                        .monospacedDigit()
                        .fixedSize()
                }
            }

            section("End set") {
                actionButton(
                    simulator.isWaitingForAppleToEndSet ? "Waiting for Apple…" : "End set",
                    key: "e",
                    systemImage: "flag.checkered"
                ) {
                    simulator.endSet()
                }
                .disabled(!isActive || simulator.isWaitingForAppleToEndSet)
                HStack {
                    Text("Apple detects the end")
                    Spacer()
                    Stepper(appleOffsetLabel, value: $simulator.appleEndOffset, in: -5 ... 5, step: 0.5)
                        .monospacedDigit()
                        .fixedSize()
                }
            }

            section("Clock and heart rate") {
                actionButton("Skip to next countdown", key: "k", systemImage: "forward.fill") {
                    simulator.skipToCountdown()
                }
                .disabled(!isActive)
                HStack {
                    Image(systemName: "heart.fill")
                        .foregroundStyle(.red)
                    Slider(value: $watch.heartRate, in: 80 ... 195, step: 1)
                    Text("\(Int(watch.heartRate)) bpm")
                        .monospacedDigit()
                        .frame(width: 64, alignment: .trailing)
                }
            }

            section("Scripted sets") {
                ForEach(SwimScenario.allCases) { scenario in
                    Button {
                        simulator.run(scenario)
                    } label: {
                        HStack {
                            Text(scenario.title)
                            Spacer()
                            if simulator.runningScenario == scenario {
                                ProgressView()
                                    .controlSize(.small)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .disabled(simulator.runningScenario != nil)
                }
                if simulator.runningScenario != nil {
                    Button("Stop", role: .destructive) {
                        simulator.stopScenario()
                    }
                }
            }
        }
        .controlSize(.large)
        .frame(width: 340)
    }

    private var appleOffsetLabel: String {
        let offset = simulator.appleEndOffset
        if offset == 0 {
            return "on time"
        }
        return String(format: "%.1f s %@", abs(offset), offset > 0 ? "late" : "early")
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
            content()
        }
    }

    private func actionButton(
        _ title: String,
        key: KeyEquivalent,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: systemImage)
                Spacer()
                Text(String(key.character).uppercased())
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .keyboardShortcut(key, modifiers: [])
    }
}
