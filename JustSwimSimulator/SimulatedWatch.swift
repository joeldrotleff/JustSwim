import Foundation
import Observation
import SwimCore

@Observable
final class SimulatedWatch: WorkoutDevice {
    struct Output: Identifiable {
        let id = UUID()
        let elapsed: TimeInterval
        let text: String
    }

    @ObservationIgnored var handlers: WorkoutDeviceHandlers?
    var heartRate: Double = 120 {
        didSet {
            if isRunning {
                handlers?.heartRate(heartRate)
            }
        }
    }

    private(set) var outputs: [Output] = []
    private var isRunning = false
    private var clockElapsedAtStart: TimeInterval = 0
    private var clockStartDate: Date?

    var workoutElapsed: TimeInterval? {
        workoutElapsed(at: .now)
    }

    func workoutElapsed(at date: Date) -> TimeInterval? {
        guard isRunning else { return nil }
        guard let clockStartDate else { return clockElapsedAtStart }
        return clockElapsedAtStart + date.timeIntervalSince(clockStartDate)
    }

    func jumpClock(by seconds: TimeInterval) {
        guard isRunning, seconds > 0 else { return }
        clockElapsedAtStart += seconds
    }

    func sendAppleEvent(_ kind: SwimEventKind, start: TimeInterval, end: TimeInterval) {
        handlers?.appleEvent(
            RawSwimEvent(
                kind: kind,
                startElapsed: start,
                endElapsed: end,
                recordedAtElapsed: workoutElapsed ?? end,
                strokeStyle: kind == .pauseOrResumeRequest ? nil : .freestyle
            )
        )
    }

    func sendAccelerometerSamples(_ samples: [AccelerometerSample]) {
        for sample in samples {
            handlers?.accelerometerSample(sample)
        }
    }

    func prepareAndRecoverActiveWorkout(clock _: WorkoutClock) async -> RecoveredWorkout? {
        nil
    }

    func startWorkout(id _: UUID, pool _: PoolConfiguration, clock _: WorkoutClock) async throws -> Date {
        outputs = []
        clockElapsedAtStart = 0
        clockStartDate = Date()
        isRunning = true
        handlers?.heartRate(heartRate)
        return Date()
    }

    func heartRateZoneTracker(settings: SwimSettings) async -> HeartRateZoneTracker {
        HeartRateZoneTracker(
            restingHeartRate: settings.restingHeartRateOverride ?? 60,
            maxHeartRate: settings.maxHeartRateOverride ?? 190
        )
    }

    func pause() {
        clockElapsedAtStart = workoutElapsed ?? clockElapsedAtStart
        clockStartDate = nil
    }

    func resume() {
        clockStartDate = Date()
    }

    func saveCorrectedIntervals(_ intervals: [AdjustedWorkoutInterval]) {
        log("Saved \(intervals.count) corrected events to Health")
    }

    func endWorkout(saving _: WorkoutDebugRecord) async {
        isRunning = false
        clockStartDate = nil
    }

    func play(_ haptic: WorkoutHaptic) {
        log("Haptic: \(haptic.rawValue)")
    }

    func enableWaterLock() {
        log("Water Lock on")
    }

    private func log(_ text: String) {
        outputs.insert(Output(elapsed: workoutElapsed ?? 0, text: text), at: 0)
        if outputs.count > 6 {
            outputs.removeLast(outputs.count - 6)
        }
    }
}
