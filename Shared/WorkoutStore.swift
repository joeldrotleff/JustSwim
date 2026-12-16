import Foundation
import Observation
import SwimCore

@MainActor
@Observable
final class WorkoutStore {
    var settings: SwimSettings
    var isWorkoutActive = false
    var isEndingWorkout = false
    var isPaused = false
    var elapsed: TimeInterval = 0
    var engine: SetTimingEngine
    var heartRateTracker: HeartRateZoneTracker
    var lastEndedWorkout: WorkoutDebugRecord?
    var statusNotice: String?
    var setStartCountdown: SetStartCountdown?

    private let device: WorkoutDevice
    private let settingsStorage = SettingsStorage()
    private let clock = WorkoutClock()
    private var tapDetector: WallTapDetector
    private var activeWorkoutID = UUID()
    private var workoutStartDate: Date?
    private var activeCalories: Double = 0
    private var recordedSampleCount = 0
    private var recentSamplesPreview: [AccelerometerSample] = []
    private var timerTask: Task<Void, Never>?
    private var noticeClearTask: Task<Void, Never>?
    private var setCountdownTask: Task<Void, Never>?
    private var unsavedIntervals: [AdjustedWorkoutInterval] = []
    private var saveIntervalsTask: Task<Void, Never>?

    init(device: WorkoutDevice) {
        self.device = device
        let loaded = settingsStorage.load()
        settings = loaded
        engine = SetTimingEngine(settings: loaded)
        tapDetector = WallTapDetector(
            accelerationThreshold: loaded.tapAccelerationThreshold,
            cooldownSeconds: loaded.tapCooldownSeconds
        )
        heartRateTracker = Self.defaultHeartRateTracker(settings: loaded)

        device.handlers = WorkoutDeviceHandlers(
            appleEvent: { [weak self] event in self?.handleAppleEvent(event) },
            accelerometerSample: { [weak self] sample in self?.processAccelerometerSample(sample) },
            heartRate: { [weak self] bpm in self?.heartRateTracker.recordHeartRate(bpm, duration: 0) },
            activeCalories: { [weak self] calories in self?.activeCalories = calories },
            sessionRunning: { [weak self] in
                guard let self, self.isWorkoutActive, !self.isPaused else { return }
                self.device.enableWaterLock()
            },
            error: { [weak self] message in self?.showNotice(message) }
        )
    }

    var pool: PoolConfiguration {
        settings.pool
    }

    var intervalCountdown: IntervalCountdownState {
        guard isWorkoutActive, !isPaused else { return .hidden }
        switch engine.phase {
        case .ready, .resting:
            return IntervalCountdownState.evaluate(elapsed: elapsed)
        case .swimming, .calculating:
            return .hidden
        }
    }

    func prepare() async {
        guard !isWorkoutActive, !isEndingWorkout,
              let recovered = await device.prepareAndRecoverActiveWorkout(clock: clock),
              !isWorkoutActive
        else {
            return
        }
        beginTracking(
            workoutID: recovered.id,
            startDate: recovered.startDate,
            elapsed: device.workoutElapsed(at: .now) ?? 0,
            isPaused: recovered.isPaused
        )
    }

    func updatePool(_ pool: PoolConfiguration) {
        guard !isWorkoutActive else { return }
        settings.pool = pool
        engine = SetTimingEngine(settings: settings)
        settingsStorage.save(settings)
    }

    func startWorkout() {
        guard !isWorkoutActive, !isEndingWorkout else { return }
        let workoutID = UUID()
        beginTracking(workoutID: workoutID, startDate: Date(), elapsed: 0, isPaused: false)

        let pool = settings.pool
        Task {
            do {
                workoutStartDate = try await device.startWorkout(id: workoutID, pool: pool, clock: clock)
                device.enableWaterLock()
            } catch {
                showNotice("HealthKit: \(error.localizedDescription)")
            }
        }
    }

    private func beginTracking(
        workoutID: UUID,
        startDate: Date,
        elapsed startElapsed: TimeInterval,
        isPaused startsPaused: Bool
    ) {
        lastEndedWorkout = nil
        activeWorkoutID = workoutID
        engine = SetTimingEngine(settings: settings)
        tapDetector = WallTapDetector(
            accelerationThreshold: settings.tapAccelerationThreshold,
            cooldownSeconds: settings.tapCooldownSeconds
        )
        heartRateTracker = Self.defaultHeartRateTracker(settings: settings)
        recentSamplesPreview = []
        recordedSampleCount = 0
        activeCalories = 0
        elapsed = startElapsed
        clock.set(startElapsed)
        workoutStartDate = startDate
        isPaused = startsPaused
        isWorkoutActive = true
        startClockLoop()

        let currentSettings = settings
        Task {
            let tracker = await device.heartRateZoneTracker(settings: currentSettings)
            guard isWorkoutActive, activeWorkoutID == workoutID else { return }
            let currentHeartRate = heartRateTracker.currentHeartRate
            heartRateTracker = tracker
            if let currentHeartRate {
                heartRateTracker.recordHeartRate(currentHeartRate, duration: 0)
            }
        }
    }

    func togglePause() {
        guard isWorkoutActive else { return }
        elapsed = currentElapsed
        isPaused.toggle()
        if isPaused {
            device.pause()
        } else {
            device.resume()
            device.enableWaterLock()
        }
    }

    func toggleWaterLock() {
        device.enableWaterLock()
    }

    func startSetCountdown() {
        guard setCountdownTask == nil, !isEndingWorkout else { return }
        if !isWorkoutActive {
            startWorkout()
        } else if isPaused {
            togglePause()
        }
        setCountdownTask = Task {
            await runSetCountdown()
            setCountdownTask = nil
        }
    }

    func endWorkout() {
        guard isWorkoutActive else { return }
        setCountdownTask?.cancel()
        timerTask?.cancel()
        timerTask = nil

        let finalElapsed = currentElapsed
        saveUnsavedIntervals()
        if let flushed = engine.finalizeOpenSetIfNeeded(at: finalElapsed) {
            device.saveCorrectedIntervals(flushed.adjustedIntervals)
        }
        let record = WorkoutDebugRecord(
            id: activeWorkoutID,
            startedAt: workoutStartDate ?? Date().addingTimeInterval(-finalElapsed),
            endedAt: Date(),
            totalElapsed: finalElapsed,
            pool: settings.pool,
            sets: engine.completedSets,
            rawEvents: engine.rawEvents,
            wallTapCandidates: engine.wallTapCandidates,
            accelerometerSamples: recentSamplesPreview,
            recordedSampleCount: recordedSampleCount,
            heartRateZones: heartRateTracker.zones,
            averageHeartRate: heartRateTracker.averageHeartRate,
            activeCalories: activeCalories,
            settingsSnapshot: settings
        )

        isWorkoutActive = false
        isPaused = false
        isEndingWorkout = true
        Task {
            await device.endWorkout(saving: record)
            lastEndedWorkout = record
            isEndingWorkout = false
        }
    }

    func dismissSummary() {
        lastEndedWorkout = nil
    }

    func elapsed(at date: Date) -> TimeInterval {
        guard isWorkoutActive, !isPaused else { return elapsed }
        return device.workoutElapsed(at: date) ?? elapsed
    }

    private var currentElapsed: TimeInterval {
        elapsed(at: .now)
    }

    private func runSetCountdown() async {
        for secondsLeft in stride(from: SetStartCountdown.startingSeconds, to: 0, by: -1) {
            setStartCountdown = SetStartCountdown(secondsLeft: secondsLeft)
            device.play(.click)
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, isWorkoutActive else {
                setStartCountdown = nil
                return
            }
        }
        setStartCountdown = SetStartCountdown(secondsLeft: 0)
        engine.recordCountdownGo(at: currentElapsed)
        device.play(.start)
        try? await Task.sleep(for: .seconds(1))
        setStartCountdown = nil
    }

    private func handleAppleEvent(_ event: RawSwimEvent) {
        guard isWorkoutActive else { return }

        if event.kind == .pauseOrResumeRequest {
            handleSideButtonsSetEnd()
            return
        }

        if let result = engine.handleRawEvent(event) {
            saveUnsavedIntervals()
            holdForLateCorrection(result)
            device.play(result.completedSet.usedFallbackEndTime ? .notification : .success)
        }
    }

    private func handleSideButtonsSetEnd() {
        guard !isPaused else { return }
        if let correction = engine.recordExplicitSetEnd(at: currentElapsed) {
            holdForLateCorrection(correction)
            device.play(.success)
        } else {
            device.play(.click)
        }
    }

    private func holdForLateCorrection(_ result: SetFinalizationResult) {
        unsavedIntervals = result.adjustedIntervals
        saveIntervalsTask?.cancel()
        let window = engine.lateSetEndWindow
        saveIntervalsTask = Task {
            try? await Task.sleep(for: .seconds(window))
            guard !Task.isCancelled else { return }
            saveUnsavedIntervals()
        }
    }

    private func saveUnsavedIntervals() {
        saveIntervalsTask?.cancel()
        saveIntervalsTask = nil
        guard !unsavedIntervals.isEmpty else { return }
        device.saveCorrectedIntervals(unsavedIntervals)
        unsavedIntervals = []
    }

    private func processAccelerometerSample(_ sample: AccelerometerSample) {
        guard isWorkoutActive else { return }
        recordedSampleCount += 1
        recentSamplesPreview.append(sample)
        if recentSamplesPreview.count > 250 {
            recentSamplesPreview.removeFirst(recentSamplesPreview.count - 250)
        }

        switch engine.phase {
        case .ready, .resting:
            if engine.isWaitingForLateWallTap(at: sample.elapsed) {
                detectWallTap(in: sample)
            }
        case .swimming, .calculating:
            detectWallTap(in: sample)
        }
    }

    private func detectWallTap(in sample: AccelerometerSample) {
        guard let tap = tapDetector.process(sample) else { return }
        if let lateCorrection = engine.recordWallTapCandidate(tap) {
            holdForLateCorrection(lateCorrection)
            device.play(.success)
        } else if tap.accepted {
            device.play(.click)
        }
    }

    private func startClockLoop() {
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            var lastTick = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, !Task.isCancelled, self.isWorkoutActive else { break }
                let now = Date()
                let wallClockDelta = now.timeIntervalSince(lastTick)
                lastTick = now
                guard !self.isPaused else { continue }

                let newElapsed = self.device.workoutElapsed(at: now) ?? self.elapsed + wallClockDelta
                let elapsedDelta = max(0, newElapsed - self.elapsed)
                self.elapsed = newElapsed
                self.clock.set(newElapsed)

                if let heartRate = self.heartRateTracker.currentHeartRate {
                    self.heartRateTracker.recordHeartRate(heartRate, duration: elapsedDelta)
                }
                self.engine.advanceClock(to: newElapsed)
            }
        }
    }

    private func showNotice(_ text: String) {
        statusNotice = text
        noticeClearTask?.cancel()
        noticeClearTask = Task {
            try? await Task.sleep(for: .seconds(3.0))
            guard !Task.isCancelled else { return }
            statusNotice = nil
        }
    }

    private static func defaultHeartRateTracker(settings: SwimSettings) -> HeartRateZoneTracker {
        HeartRateZoneTracker(
            restingHeartRate: settings.restingHeartRateOverride ?? 60,
            maxHeartRate: settings.maxHeartRateOverride ?? 190
        )
    }
}
