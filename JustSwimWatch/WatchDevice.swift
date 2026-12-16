import Foundation
import SwimCore
import WatchKit

final class WatchDevice: WorkoutDevice {
    var handlers: WorkoutDeviceHandlers?

    private let healthKit = HealthKitSwimController()
    private let sensorRecorder = WatchSensorRecorder()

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

    func prepareAndRecoverActiveWorkout() async -> Bool {
        if await healthKit.recoverActiveWorkoutIfNeeded() {
            return true
        }
        try? await healthKit.requestAuthorizationIfNeeded()
        return false
    }

    func startWorkout(id: UUID, pool: PoolConfiguration, clock: WorkoutClock) async throws -> Date {
        sensorRecorder.start(
            workoutID: id,
            elapsedProvider: { clock.get() },
            onSample: { [weak self] sample in
                Task { @MainActor [weak self] in
                    self?.handlers?.accelerometerSample(sample)
                }
            }
        )
        let startDate = try await healthKit.startPoolSwim(pool: pool)
        StartPoolSwimIntent.donateActionButtonCountdown()
        return startDate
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
