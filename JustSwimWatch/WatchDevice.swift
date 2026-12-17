import Foundation
import SwimCore
import WatchKit

final class WatchDevice: WorkoutDevice {
    var handlers: WorkoutDeviceHandlers?

    private let healthKit = HealthKitSwimController()
    private let sensorRecorder = WatchSensorRecorder()
    private let defaults = UserDefaults.standard
    private let activeWorkoutIDKey = "com.joeldrotleff.JustSwim.activeWorkoutID"

    init() {
        healthKit.onRawEvent = { [weak self] event in self?.handlers?.appleEvent(event) }
        healthKit.onHeartRateUpdate = { [weak self] bpm in self?.handlers?.heartRate(bpm) }
        healthKit.onActiveCaloriesUpdate = { [weak self] calories in self?.handlers?.activeCalories(calories) }
        healthKit.onSessionRunning = { [weak self] in self?.handlers?.sessionRunning() }
        healthKit.onSessionError = { [weak self] message in self?.handlers?.error(message) }
    }

    func workoutElapsed(at date: Date) -> TimeInterval? {
        healthKit.liveElapsedTime(at: date)
    }

    func prepareAndRecoverActiveWorkout(clock: WorkoutClock) async -> RecoveredWorkout? {
        guard let recovered = await healthKit.recoverActiveWorkout() else {
            try? await healthKit.requestAuthorizationIfNeeded()
            return nil
        }
        let id = defaults.string(forKey: activeWorkoutIDKey).flatMap(UUID.init(uuidString:)) ?? UUID()
        defaults.set(id.uuidString, forKey: activeWorkoutIDKey)
        clock.set(healthKit.liveElapsedTime(at: .now) ?? 0, isRunning: !recovered.isPaused)
        startRecordingSensors(workoutID: id, clock: clock)
        StartPoolSwimIntent.donateActionButtonCountdown()
        return RecoveredWorkout(id: id, startDate: recovered.startDate, isPaused: recovered.isPaused)
    }

    func startWorkout(id: UUID, pool: PoolConfiguration, clock: WorkoutClock) async throws -> Date {
        defaults.set(id.uuidString, forKey: activeWorkoutIDKey)
        startRecordingSensors(workoutID: id, clock: clock)
        let startDate = try await healthKit.startPoolSwim(pool: pool)
        StartPoolSwimIntent.donateActionButtonCountdown()
        return startDate
    }

    private func startRecordingSensors(workoutID: UUID, clock: WorkoutClock) {
        sensorRecorder.start(
            workoutID: workoutID,
            elapsedProvider: { clock.get() },
            onSample: { [weak self] sample in
                Task { @MainActor [weak self] in
                    self?.handlers?.accelerometerSample(sample)
                }
            }
        )
    }

    func heartRateZoneTracker(settings: SwimSettings) async -> HeartRateZoneTracker {
        await healthKit.buildHeartRateZoneTracker(settings: settings)
    }

    func pause() {
        healthKit.pause()
    }

    func resume() {
        healthKit.resume()
    }

    func saveCorrectedIntervals(_ intervals: [AdjustedWorkoutInterval]) {
        healthKit.addAdjustedIntervals(intervals)
    }

    func endWorkout(saving record: WorkoutDebugRecord) async {
        defaults.removeObject(forKey: activeWorkoutIDKey)
        _ = await healthKit.end()
        await sensorRecorder.finish()
        WorkoutRecordFiles.save(record)
    }

    func play(_ haptic: WorkoutHaptic) {
        let type: WKHapticType = switch haptic {
        case .start: .start
        case .click: .click
        case .success: .success
        case .notification: .notification
        }
        WKInterfaceDevice.current().play(type)
    }

    func enableWaterLock() {
        WKInterfaceDevice.current().enableWaterLock()
    }
}
