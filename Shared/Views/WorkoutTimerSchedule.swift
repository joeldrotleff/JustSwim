import SwiftUI

nonisolated struct WorkoutTimerSchedule: TimelineSchedule {
    let workoutClockZero: Date
    let isPaused: Bool

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        let interval = mode == .lowFrequency ? 1.0 : 1.0 / 30.0
        var entries = PeriodicTimelineSchedule(from: workoutClockZero, by: interval).entries(from: startDate, mode: mode)
        let isPaused = isPaused
        return AnyIterator {
            isPaused ? nil : entries.next()
        }
    }
}
