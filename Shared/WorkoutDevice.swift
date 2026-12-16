import Foundation
import SwimCore

enum WorkoutHaptic: String {
    case start
    case click
    case success
    case notification
}

struct WorkoutDeviceHandlers {
    var appleEvent: (RawSwimEvent) -> Void
    var accelerometerSample: (AccelerometerSample) -> Void
    var heartRate: (Double) -> Void
    var activeCalories: (Double) -> Void
    var sessionRunning: () -> Void
    var error: (String) -> Void
}

struct RecoveredWorkout {
    let id: UUID
    let startDate: Date
    let isPaused: Bool
}

protocol WorkoutDevice: AnyObject {
    var handlers: WorkoutDeviceHandlers? { get set }

    func workoutElapsed(at date: Date) -> TimeInterval?

    func prepareAndRecoverActiveWorkout(clock: WorkoutClock) async -> RecoveredWorkout?
    func startWorkout(id: UUID, pool: PoolConfiguration, clock: WorkoutClock) async throws -> Date
    func heartRateZoneTracker(settings: SwimSettings) async -> HeartRateZoneTracker
    func pause()
    func resume()
    func saveCorrectedIntervals(_ intervals: [AdjustedWorkoutInterval])
    func endWorkout(saving record: WorkoutDebugRecord) async
    func play(_ haptic: WorkoutHaptic)
    func enableWaterLock()
}

final nonisolated class WorkoutClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: TimeInterval = 0

    func set(_ newValue: TimeInterval) {
        lock.lock()
        value = newValue
        lock.unlock()
    }

    func get() -> TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}
