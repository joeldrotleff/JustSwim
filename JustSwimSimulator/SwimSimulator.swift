import Foundation
import Observation
import SwimCore

enum SwimScenario: String, CaseIterable, Identifiable {
    case touchThenSideButtons
    case sideButtonsWithoutTouch
    case noButtonPress

    var id: String { rawValue }

    var title: String {
        switch self {
        case .touchThenSideButtons: "2 laps · wall touch, then side buttons"
        case .sideButtonsWithoutTouch: "4 laps · side buttons, no wall touch"
        case .noButtonPress: "2 laps · no button press"
        }
    }
}

@Observable
final class SwimSimulator {
    let watch = SimulatedWatch()
    let store: WorkoutStore
    var lapSeconds: Double = 25
    var appleEndOffset: Double = 2
    private(set) var runningScenario: SwimScenario?
    private(set) var isWaitingForAppleToEndSet = false

    private var nextLapStart: TimeInterval?
    private var appleSetStart: TimeInterval?
    @ObservationIgnored private var scenarioTask: Task<Void, Never>?

    init() {
        store = WorkoutStore(device: watch)
    }

    private var now: TimeInterval {
        watch.workoutElapsed ?? 0
    }

    func pressActionButton() {
        store.startSetCountdown()
    }

    func pushOff() {
        if !store.isWorkoutActive {
            store.startWorkout()
        }
        nextLapStart = now
    }

    func swimLap() {
        guard store.isWorkoutActive else { return }
        let start = nextLapStart ?? now
        watch.jumpClock(by: lapSeconds)
        let end = now
        appleSetStart = appleSetStart ?? start
        nextLapStart = end
        watch.sendAppleEvent(.lap, start: start, end: end)
    }

    func endSet() {
        guard store.isWorkoutActive, !isWaitingForAppleToEndSet else { return }
        let swimmerEnd = now
        let appleEnd = swimmerEnd + appleEndOffset
        if appleEndOffset <= 0 {
            appleEndsSet(at: appleEnd)
            touchWallThenPressSideButtons()
            return
        }
        touchWallThenPressSideButtons()
        isWaitingForAppleToEndSet = true
        Task {
            try? await Task.sleep(for: .seconds(appleEndOffset))
            isWaitingForAppleToEndSet = false
            appleEndsSet(at: appleEnd)
        }
    }

    func skipToCountdown() {
        let nextMark = max(15, ((now + 3.1) / 15).rounded(.up) * 15)
        watch.jumpClock(by: max(0.1, nextMark - 3 - now))
    }

    func run(_ scenario: SwimScenario) {
        scenarioTask?.cancel()
        runningScenario = scenario
        scenarioTask = Task {
            try? await perform(scenario)
            if !Task.isCancelled {
                runningScenario = nil
            }
        }
    }

    func stopScenario() {
        scenarioTask?.cancel()
        scenarioTask = nil
        runningScenario = nil
    }

    private func touchWallThenPressSideButtons() {
        watch.sendAccelerometerSamples(WallTouchFinder.syntheticTouchSamples(at: now, peakAcceleration: 4.6))
        watch.jumpClock(by: 1.0)
        pressSideButtons()
    }

    private func pressSideButtons() {
        watch.sendAppleEvent(.pauseOrResumeRequest, start: now, end: now)
    }

    private func appleEndsSet(at end: TimeInterval) {
        guard store.isWorkoutActive else { return }
        let start = appleSetStart ?? max(0, end - lapSeconds)
        watch.sendAppleEvent(.segment, start: start, end: end)
        appleSetStart = nil
        nextLapStart = nil
    }

    private func perform(_ scenario: SwimScenario) async throws {
        if !store.isWorkoutActive {
            store.startWorkout()
            try await wait(0.3)
        }

        switch scenario {
        case .touchThenSideButtons:
            skipToCountdown()
            try await wait(3.2)
            pushOff()
            try await swimLaps(2)
            touchWallThenPressSideButtons()
            try await wait(1.8)
            watch.jumpClock(by: 2.4)
            appleEndsSet(at: now)

        case .sideButtonsWithoutTouch:
            jumpToNextMark()
            pushOff()
            try await swimLaps(4)
            pressSideButtons()
            try await wait(2)
            watch.jumpClock(by: 3)
            appleEndsSet(at: now)

        case .noButtonPress:
            jumpToNextMark()
            pushOff()
            try await swimLaps(2)
            try await wait(1)
            appleEndsSet(at: now)
        }
    }

    private func swimLaps(_ count: Int) async throws {
        for _ in 0 ..< count {
            try await wait(1)
            swimLap()
        }
    }

    private func jumpToNextMark() {
        let nextMark = (now / 15).rounded(.up) * 15
        watch.jumpClock(by: nextMark - now)
    }

    private func wait(_ seconds: Double) async throws {
        try await Task.sleep(for: .seconds(seconds))
    }
}
