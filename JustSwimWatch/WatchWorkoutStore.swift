import Foundation
import Observation
import SwimCore
import WatchKit

@MainActor
@Observable
final class WatchWorkoutStore {
    var settings: SwimSettings
    var isWorkoutActive = false
    var isPaused = false
    var isWaterLockActive = false
    var isPhoneReachable = false
    var elapsed: TimeInterval = 0
    var activeCalories: Double = 0
    var recordedSampleCount: Int = 0
    var engine: SetTimingEngine
    var heartRateTracker: HeartRateZoneTracker
    var lastEndedWorkout: WorkoutDebugRecord?
    var statusNotice: String?
    var setStartCountdown: SetStartCountdown?

    private let settingsStorage = WatchSettingsStorage()
    private let bridge = WatchBridgeClient()
    private let sensorRecorder = WatchSensorRecorder()
    private let healthKit = HealthKitSwimController()
    private var tapDetector: WallTapDetector
    private var pushOffDetector: PushOffDetector
    private var activeWorkoutID = UUID()
    private var workoutStartDate: Date?
    private var isActiveSessionRealHealthKit = false
    private var recentSamplesPreview: [AccelerometerSample] = []
    private var currentSetLapCursorElapsed: TimeInterval = 0
    private var simulatedAppleStartDelay: TimeInterval = 1.8
    private var timerTask: Task<Void, Never>?
    private var scenarioTask: Task<Void, Never>?
    private var noticeClearTask: Task<Void, Never>?
    private var setCountdownTask: Task<Void, Never>?
    private var lastSnapshotPushTime: TimeInterval = -1
    private var lastElapsedSnapshot = ElapsedClockBox()

    init() {
        let loaded = settingsStorage.load()
        settings = loaded
        engine = SetTimingEngine(settings: loaded)
        tapDetector = WallTapDetector(
            accelerationThreshold: loaded.tapAccelerationThreshold,
            cooldownSeconds: loaded.tapCooldownSeconds
        )
        pushOffDetector = PushOffDetector(
            accelerationThreshold: loaded.pushOffAccelerationThreshold
        )
        heartRateTracker = HeartRateZoneTracker(
            restingHeartRate: loaded.restingHeartRateOverride ?? 60,
            maxHeartRate: loaded.maxHeartRateOverride ?? 190
        )

        healthKit.onRawEvent = { [weak self] rawEvent in
            self?.handleRealHealthKitEvent(rawEvent)
        }
        healthKit.onHeartRateUpdate = { [weak self] bpm in
            guard let self else { return }
            self.heartRateTracker.recordHeartRate(bpm, duration: 0)
            self.pushSnapshot(force: false)
        }
        healthKit.onActiveCaloriesUpdate = { [weak self] calories in
            self?.activeCalories = calories
        }
        healthKit.onSessionRunning = { [weak self] in
            guard let self, self.isActiveSessionRealHealthKit, !self.isPaused else { return }
            self.enableWaterLockIfAllowed()
        }
        healthKit.onSessionError = { [weak self] message in
            self?.showNotice(message)
        }

        bridge.onReceiveMessage = { [weak self] message in
            guard let self else { return nil }
            self.handleBridgeMessage(message)
            return self.makeSnapshot()
        }
        bridge.onReachabilityChange = { [weak self] reachable in
            guard let self else { return }
            self.isPhoneReachable = reachable
            self.pushSnapshot(force: true)
        }
        bridge.activate()
    }

    var pool: PoolConfiguration {
        settings.pool
    }

    var isDebugModeEnabled: Bool {
        settings.isDebugModeEnabled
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

    func prepareForRealWorkoutsIfNeeded() async {
        guard !settings.isDebugModeEnabled else { return }
        if await healthKit.recoverActiveWorkoutIfNeeded() {
            isActiveSessionRealHealthKit = true
            isWorkoutActive = true
            isPaused = false
            elapsed = healthKit.liveElapsedTime ?? 0
            lastElapsedSnapshot.set(elapsed)
            startClockLoop()
            pushSnapshot(force: true)
            return
        }
        try? await healthKit.requestAuthorizationIfNeeded()
    }

    func updatePool(_ pool: PoolConfiguration) {
        guard !isWorkoutActive else { return }
        settings.pool = pool
        persistAndSyncSettings()
    }

    func setDebugMode(_ enabled: Bool) {
        guard !isWorkoutActive else { return }
        settings.isDebugModeEnabled = enabled
        persistAndSyncSettings()
    }

    func startWorkout() {
        guard !isWorkoutActive else { return }
        scenarioTask?.cancel()
        lastEndedWorkout = nil

        activeWorkoutID = UUID()
        engine = SetTimingEngine(settings: settings)
        tapDetector = WallTapDetector(
            accelerationThreshold: settings.tapAccelerationThreshold,
            cooldownSeconds: settings.tapCooldownSeconds
        )
        pushOffDetector = PushOffDetector(
            accelerationThreshold: settings.pushOffAccelerationThreshold
        )
        heartRateTracker = HeartRateZoneTracker(
            restingHeartRate: settings.restingHeartRateOverride ?? 60,
            maxHeartRate: settings.maxHeartRateOverride ?? 190
        )
        recentSamplesPreview = []
        recordedSampleCount = 0
        elapsed = 0
        lastElapsedSnapshot.set(0)
        activeCalories = 0
        currentSetLapCursorElapsed = 0
        simulatedAppleStartDelay = 1.8
        workoutStartDate = Date()
        isPaused = false
        isWorkoutActive = true
        isActiveSessionRealHealthKit = !settings.isDebugModeEnabled

        let clockBox = lastElapsedSnapshot
        let useHardwareAccel = !settings.isDebugModeEnabled
        sensorRecorder.start(
            workoutID: activeWorkoutID,
            useHardwareAccelerometer: useHardwareAccel,
            elapsedProvider: { clockBox.get() },
            onHardwareSample: { [weak self] sample in
                Task { @MainActor [weak self] in
                    self?.processAccelerometerSample(sample, source: .accelerometer, alreadyWrittenToDisk: true)
                }
            }
        )

        if settings.isDebugModeEnabled {
            isWaterLockActive = false
            heartRateTracker.recordHeartRate(118, duration: 0)
            startClockLoop()
            pushSnapshot(force: true)
        } else {
            startClockLoop()
            pushSnapshot(force: true)

            let currentPool = settings.pool
            let currentSettings = settings
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    let startDate = try await self.healthKit.startPoolSwim(pool: currentPool)
                    self.workoutStartDate = startDate
                    self.enableWaterLockIfAllowed()
                    StartPoolSwimIntent.donateActionButtonCountdown()
                } catch {
                    self.showNotice("HealthKit: \(error.localizedDescription)")
                }
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                let tracker = await self.healthKit.buildHeartRateZoneTracker(settings: currentSettings)
                if self.isWorkoutActive, self.isActiveSessionRealHealthKit {
                    let existingHR = self.heartRateTracker.currentHeartRate
                    self.heartRateTracker = tracker
                    if let existingHR {
                        self.heartRateTracker.recordHeartRate(existingHR, duration: 0)
                    }
                }
            }
        }
    }

    func togglePause() {
        guard isWorkoutActive else { return }
        isPaused.toggle()
        if isPaused {
            if isActiveSessionRealHealthKit {
                healthKit.pause()
            } else {
                engine.handleRawEvent(
                    RawSwimEvent(
                        kind: .pause,
                        startElapsed: elapsed,
                        endElapsed: elapsed,
                        recordedAtElapsed: elapsed
                    )
                )
            }
        } else if isActiveSessionRealHealthKit {
            healthKit.resume()
            enableWaterLockIfAllowed()
        } else {
            engine.handleRawEvent(
                RawSwimEvent(
                    kind: .resume,
                    startElapsed: elapsed,
                    endElapsed: elapsed,
                    recordedAtElapsed: elapsed
                )
            )
        }
        pushSnapshot(force: true)
    }

    func toggleWaterLock() {
        if settings.isDebugModeEnabled {
            isWaterLockActive.toggle()
            showNotice(isWaterLockActive ? "Water Lock (Simulated)" : "Water Lock Off")
        } else {
            enableWaterLockIfAllowed()
        }
    }

    func handleSideButtonsSetEnd() {
        guard isWorkoutActive, !isPaused else { return }
        let updatedSet = engine.recordExplicitSetEnd(at: elapsed)
        WKInterfaceDevice.current().play(updatedSet != nil ? .success : .click)
        pushSnapshot(force: true)
    }

    func startSetCountdown() {
        guard setCountdownTask == nil else { return }
        if !isWorkoutActive {
            startWorkout()
        } else if isPaused {
            togglePause()
        }
        setCountdownTask = Task { @MainActor [weak self] in
            await self?.runSetCountdown()
            self?.setCountdownTask = nil
        }
    }

    private func runSetCountdown() async {
        for secondsLeft in stride(from: SetStartCountdown.startingSeconds, to: 0, by: -1) {
            setStartCountdown = SetStartCountdown(secondsLeft: secondsLeft)
            WKInterfaceDevice.current().play(.click)
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, isWorkoutActive else {
                setStartCountdown = nil
                return
            }
        }
        setStartCountdown = SetStartCountdown(secondsLeft: 0)
        engine.recordCountdownGo(at: currentElapsed)
        WKInterfaceDevice.current().play(.start)
        pushSnapshot(force: true)
        try? await Task.sleep(for: .seconds(1))
        setStartCountdown = nil
    }

    private var currentElapsed: TimeInterval {
        isActiveSessionRealHealthKit ? healthKit.liveElapsedTime ?? elapsed : elapsed
    }

    func endWorkout() {
        guard isWorkoutActive else { return }
        scenarioTask?.cancel()
        setCountdownTask?.cancel()
        timerTask?.cancel()
        timerTask = nil

        let wasRealHealthKit = isActiveSessionRealHealthKit
        let finalElapsed = healthKit.liveElapsedTime ?? elapsed
        if let flushed = engine.finalizeOpenSetIfNeeded(at: finalElapsed), wasRealHealthKit {
            healthKit.addAdjustedIntervals(flushed.adjustedIntervals)
        }
        let workoutID = activeWorkoutID
        let startedAt = workoutStartDate ?? Date().addingTimeInterval(-finalElapsed)
        let endedAt = Date()
        let poolSnapshot = settings.pool
        let simulatedFlag = !wasRealHealthKit
        let completedSets = engine.completedSets
        let rawEvents = engine.rawEvents
        let pushOffs = engine.pushOffCandidates
        let taps = engine.wallTapCandidates
        let previewSamples = recentSamplesPreview
        let hrZones = heartRateTracker.zones
        let avgHR = heartRateTracker.averageHeartRate
        let calories = activeCalories
        let settingsSnapshot = settings

        isWorkoutActive = false
        isPaused = false
        isWaterLockActive = false
        isActiveSessionRealHealthKit = false

        Task { @MainActor [weak self] in
            guard let self else { return }
            if wasRealHealthKit {
                _ = await self.healthKit.end()
            }

            let recording = await self.sensorRecorder.finish()
            let totalSamples = max(recording.sampleCount, self.recordedSampleCount)
            let record = WorkoutDebugRecord(
                id: workoutID,
                startedAt: startedAt,
                endedAt: endedAt,
                totalElapsed: finalElapsed,
                pool: poolSnapshot,
                isSimulated: simulatedFlag,
                sets: completedSets,
                rawEvents: rawEvents,
                pushOffCandidates: pushOffs,
                wallTapCandidates: taps,
                accelerometerSamples: previewSamples,
                recordedSampleCount: totalSamples,
                heartRateZones: hrZones,
                averageHeartRate: avgHR,
                activeCalories: calories,
                settingsSnapshot: settingsSnapshot
            )

            self.lastEndedWorkout = record
            self.bridge.send(.completedWorkout(record))
            self.bridge.transferWorkoutRecordFile(record)
            if let fileURL = recording.url {
                self.bridge.transferSensorFile(fileURL, workoutID: workoutID, sampleCount: totalSamples)
            }
            self.pushSnapshot(force: true)
        }
    }

    func dismissSummary() {
        lastEndedWorkout = nil
    }

    func executeVirtualSwimmer(_ command: VirtualSwimmerCommand) {
        switch command {
        case .startWorkout:
            startWorkout()
        case .pauseWorkout:
            if isWorkoutActive, !isPaused { togglePause() }
        case .resumeWorkout:
            if isWorkoutActive, isPaused { togglePause() }
        case .endWorkout:
            endWorkout()
        case .pushOff:
            simulatePushOff()
        case let .completeLap(stroke):
            simulateLap(stroke: stroke)
        case let .tapWall(peakAcceleration):
            simulateWallTap(peakAcceleration: peakAcceleration)
        case .pressSideButtonsEndSet:
            handleSideButtonsSetEnd()
        case .pressActionButton:
            startSetCountdown()
        case .appleEndSet:
            simulateAppleEndSet()
        case let .setHeartRate(bpm):
            heartRateTracker.recordHeartRate(bpm, duration: 0)
            pushSnapshot(force: true)
        case let .advanceClock(seconds):
            advanceSimulatedClock(by: seconds)
        case let .runScenario(scenario):
            runScenario(scenario)
        }
    }

    func simulatePushOff(appleStartDelay: TimeInterval = 1.8, peakAcceleration: Double = 2.4) {
        if !isWorkoutActive {
            startWorkout()
        }
        simulatedAppleStartDelay = appleStartDelay
        currentSetLapCursorElapsed = elapsed + appleStartDelay

        let samples = PushOffDetector.syntheticPushOffSamples(
            at: elapsed,
            peakAcceleration: peakAcceleration
        )
        ingestSimulatedSamples(samples)
        if case .ready = engine.phase {
            engine.recordPushOff(at: elapsed)
        } else if case .resting = engine.phase {
            engine.recordPushOff(at: elapsed)
        }

        let currentHR = heartRateTracker.currentHeartRate ?? 125
        heartRateTracker.recordHeartRate(min(172, max(136, currentHR + 12)), duration: 0)
        WKInterfaceDevice.current().play(.start)
        pushSnapshot(force: true)
    }

    func simulateLap(stroke: SwimStrokeStyle = .freestyle) {
        guard isWorkoutActive else { return }
        let lapStart: TimeInterval
        if engine.lapsInCurrentSet == 0 {
            if case let .swimming(_, setStart) = engine.phase, let setStart {
                lapStart = setStart + simulatedAppleStartDelay
            } else {
                lapStart = max(0, elapsed - 26.0)
            }
        } else {
            lapStart = currentSetLapCursorElapsed
        }

        let lapEnd = max(elapsed, lapStart + 1.0)
        if lapEnd > elapsed {
            elapsed = lapEnd
            lastElapsedSnapshot.set(elapsed)
        }
        currentSetLapCursorElapsed = lapEnd

        ingestSimulatedSamples([
            AccelerometerSample(elapsed: max(0, lapEnd - 0.1), x: 0.4, y: 1.1, z: 0.3),
            AccelerometerSample(elapsed: lapEnd, x: 1.1, y: 1.2, z: 0.4),
        ])

        engine.handleRawEvent(
            RawSwimEvent(
                kind: .lap,
                startElapsed: lapStart,
                endElapsed: lapEnd,
                recordedAtElapsed: elapsed,
                strokeStyle: stroke,
                metadataSummary: ["source": "virtualSwimmer"]
            )
        )
        activeCalories += Double(settings.pool.length) * 0.24
        let currentHR = heartRateTracker.currentHeartRate ?? 145
        heartRateTracker.recordHeartRate(min(182, max(142, currentHR + 4)), duration: 0)
        pushSnapshot(force: true)
    }

    func simulateWallTap(peakAcceleration: Double = 4.6) {
        guard isWorkoutActive else { return }
        let samples = WallTapDetector.syntheticTapSamples(
            at: elapsed,
            peakAcceleration: peakAcceleration
        )
        ingestSimulatedSamples(samples)
        pushSnapshot(force: true)
    }

    func simulateAppleEndSet() {
        guard isWorkoutActive else { return }
        let segmentStart: TimeInterval
        if let firstLap = engine.rawEvents.last(where: { $0.kind == .lap }), engine.lapsInCurrentSet == 1 {
            segmentStart = firstLap.startElapsed
        } else if case let .swimming(_, setStart) = engine.phase, let setStart {
            segmentStart = setStart + simulatedAppleStartDelay
        } else {
            segmentStart = max(0, elapsed - 55.0)
        }

        let result = engine.handleRawEvent(
            RawSwimEvent(
                kind: .segment,
                startElapsed: segmentStart,
                endElapsed: elapsed,
                recordedAtElapsed: elapsed,
                strokeStyle: .freestyle,
                metadataSummary: ["source": "virtualSwimmerAutoSet"]
            )
        )

        if let completed = result?.completedSet {
            let currentHR = heartRateTracker.currentHeartRate ?? 155
            heartRateTracker.recordHeartRate(max(118, currentHR - 14), duration: 0)
            WKInterfaceDevice.current().play(completed.usedFallbackEndTime ? .notification : .success)
        }
        pushSnapshot(force: true)
    }

    func advanceSimulatedClock(by seconds: TimeInterval) {
        guard isWorkoutActive, seconds > 0 else { return }
        elapsed += seconds
        lastElapsedSnapshot.set(elapsed)
        if let hr = heartRateTracker.currentHeartRate {
            heartRateTracker.recordHeartRate(hr, duration: seconds)
        }
        engine.advanceClock(to: elapsed)
        pushSnapshot(force: true)
    }

    func runScenario(_ scenario: VirtualSwimmerScenario) {
        scenarioTask?.cancel()
        if !isWorkoutActive {
            startWorkout()
        }
        isPaused = false

        scenarioTask = Task { @MainActor [weak self] in
            guard let self else { return }

            switch scenario {
            case .fiftyYardTapAndSideButtons:
                let nextMark = max(15.0, ceil((self.elapsed + 4.5) / 15.0) * 15.0)
                let jumpToCountdown = max(0, nextMark - 4.0 - self.elapsed)
                if jumpToCountdown > 0 {
                    self.advanceSimulatedClock(by: jumpToCountdown)
                }
                try? await Task.sleep(for: .seconds(4.2))
                guard !Task.isCancelled else { return }

                self.simulatePushOff(appleStartDelay: 2.1, peakAcceleration: 2.5)
                try? await Task.sleep(for: .seconds(1.2))
                guard !Task.isCancelled else { return }
                self.advanceSimulatedClock(by: 27.0)
                self.simulateLap(stroke: .freestyle)
                try? await Task.sleep(for: .seconds(1.2))
                guard !Task.isCancelled else { return }
                self.advanceSimulatedClock(by: 27.0)
                self.simulateLap(stroke: .freestyle)
                self.simulateWallTap(peakAcceleration: 4.8)
                try? await Task.sleep(for: .seconds(1.0))
                guard !Task.isCancelled else { return }
                self.advanceSimulatedClock(by: 1.2)
                self.handleSideButtonsSetEnd()
                try? await Task.sleep(for: .seconds(1.8))
                guard !Task.isCancelled else { return }
                self.advanceSimulatedClock(by: 2.4)
                self.simulateAppleEndSet()

            case .lateAppleStartWithPushOff:
                let nextMark = max(15.0, ceil(self.elapsed / 15.0) * 15.0)
                if nextMark > self.elapsed {
                    self.advanceSimulatedClock(by: nextMark - self.elapsed)
                }
                self.simulatePushOff(appleStartDelay: 8.2, peakAcceleration: 2.6)
                try? await Task.sleep(for: .seconds(1.1))
                guard !Task.isCancelled else { return }
                self.advanceSimulatedClock(by: 27.0)
                self.simulateLap(stroke: .freestyle)
                try? await Task.sleep(for: .seconds(1.1))
                guard !Task.isCancelled else { return }
                self.advanceSimulatedClock(by: 28.0)
                self.simulateLap(stroke: .freestyle)
                self.simulateWallTap(peakAcceleration: 4.7)
                try? await Task.sleep(for: .seconds(1.6))
                guard !Task.isCancelled else { return }
                self.advanceSimulatedClock(by: 2.0)
                self.simulateAppleEndSet()

            case .hundredYardWithTap:
                let nextMark = max(15.0, ceil(self.elapsed / 15.0) * 15.0)
                if nextMark > self.elapsed {
                    self.advanceSimulatedClock(by: nextMark - self.elapsed)
                }
                self.simulatePushOff(appleStartDelay: 1.8, peakAcceleration: 2.4)
                for lap in 1 ... 4 {
                    try? await Task.sleep(for: .seconds(0.9))
                    guard !Task.isCancelled else { return }
                    self.advanceSimulatedClock(by: lap == 1 ? 24.5 : 25.5)
                    self.simulateLap(stroke: .freestyle)
                }
                self.simulateWallTap(peakAcceleration: 4.9)
                try? await Task.sleep(for: .seconds(2.0))
                guard !Task.isCancelled else { return }
                self.advanceSimulatedClock(by: 3.0)
                self.simulateAppleEndSet()

            case .fiftyYardMissedTap:
                let nextMark = max(15.0, ceil(self.elapsed / 15.0) * 15.0)
                if nextMark > self.elapsed {
                    self.advanceSimulatedClock(by: nextMark - self.elapsed)
                }
                self.simulatePushOff(appleStartDelay: 2.0, peakAcceleration: 2.3)
                try? await Task.sleep(for: .seconds(1.2))
                guard !Task.isCancelled else { return }
                self.advanceSimulatedClock(by: 28.0)
                self.simulateLap(stroke: .freestyle)
                try? await Task.sleep(for: .seconds(1.2))
                guard !Task.isCancelled else { return }
                self.advanceSimulatedClock(by: 31.0)
                self.simulateLap(stroke: .freestyle)
                self.simulateAppleEndSet()
            }
        }
    }

    private func handleRealHealthKitEvent(_ rawEvent: RawSwimEvent) {
        guard isWorkoutActive else { return }

        if rawEvent.kind == .pauseOrResumeRequest {
            handleSideButtonsSetEnd()
            return
        }

        if let result = engine.handleRawEvent(rawEvent) {
            healthKit.addAdjustedIntervals(result.adjustedIntervals)
            WKInterfaceDevice.current().play(
                result.completedSet.usedFallbackEndTime ? .notification : .success
            )
        }
        pushSnapshot(force: true)
    }

    private func ingestSimulatedSamples(_ samples: [AccelerometerSample]) {
        sensorRecorder.record(samples: samples)
        for sample in samples {
            processAccelerometerSample(sample, source: .simulated, alreadyWrittenToDisk: true)
        }
    }

    private func processAccelerometerSample(
        _ sample: AccelerometerSample,
        source: WallTapSource,
        alreadyWrittenToDisk: Bool
    ) {
        if !alreadyWrittenToDisk {
            sensorRecorder.record(samples: [sample])
        }
        recordedSampleCount += 1
        recentSamplesPreview.append(sample)
        if recentSamplesPreview.count > 250 {
            recentSamplesPreview.removeFirst(recentSamplesPreview.count - 250)
        }

        switch engine.phase {
        case .ready, .resting:
            if let pushOff = pushOffDetector.process(sample, source: source) {
                engine.recordPushOffCandidate(pushOff)
            }
        case .swimming, .calculating:
            if let tap = tapDetector.process(sample, source: source) {
                engine.recordWallTapCandidate(tap)
                if tap.accepted {
                    WKInterfaceDevice.current().play(.click)
                }
            }
        }
    }

    private func startClockLoop() {
        timerTask?.cancel()
        timerTask = Task { @MainActor [weak self] in
            var lastTick = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, !Task.isCancelled, self.isWorkoutActive else { break }
                let now = Date()
                let delta = now.timeIntervalSince(lastTick)
                lastTick = now
                guard !self.isPaused else { continue }

                if self.isActiveSessionRealHealthKit, let liveElapsed = self.healthKit.liveElapsedTime {
                    self.elapsed = liveElapsed
                } else {
                    self.elapsed += delta
                }
                self.lastElapsedSnapshot.set(self.elapsed)

                if let hr = self.heartRateTracker.currentHeartRate {
                    self.heartRateTracker.recordHeartRate(hr, duration: delta)
                }
                if !self.isActiveSessionRealHealthKit {
                    let quietSample = AccelerometerSample(elapsed: self.elapsed, x: 0.04, y: 0.98, z: 0.06)
                    self.ingestSimulatedSamples([quietSample])
                }
                self.engine.advanceClock(to: self.elapsed)
                self.pushSnapshot(force: false)
            }
        }
    }

    private func enableWaterLockIfAllowed() {
        WKInterfaceDevice.current().enableWaterLock()
        isWaterLockActive = true
    }

    private func handleBridgeMessage(_ message: WatchBridgeMessage) {
        switch message {
        case let .updateSettings(incoming):
            if isWorkoutActive {
                var preserved = incoming
                preserved.isDebugModeEnabled = settings.isDebugModeEnabled
                preserved.pool = settings.pool
                settings = preserved
            } else {
                settings = incoming
                engine = SetTimingEngine(settings: incoming)
            }
            tapDetector.accelerationThreshold = settings.tapAccelerationThreshold
            tapDetector.cooldownSeconds = settings.tapCooldownSeconds
            pushOffDetector.accelerationThreshold = settings.pushOffAccelerationThreshold
            settingsStorage.save(settings)
            pushSnapshot(force: true)

        case let .virtualSwimmerCommand(command):
            if !settings.isDebugModeEnabled, !isWorkoutActive {
                settings.isDebugModeEnabled = true
                settingsStorage.save(settings)
            }
            guard settings.isDebugModeEnabled else { return }
            executeVirtualSwimmer(command)

        case .requestState:
            pushSnapshot(force: true)

        case .watchStateSnapshot, .completedWorkout:
            break
        }
    }

    private func persistAndSyncSettings() {
        settingsStorage.save(settings)
        bridge.publishSettingsContext(settings)
        bridge.send(.updateSettings(settings))
        pushSnapshot(force: true)
    }

    private func makeSnapshot() -> WatchLiveSnapshot {
        let phaseKind: WatchPhaseKind
        if !isWorkoutActive {
            phaseKind = .idle
        } else {
            switch engine.phase {
            case .ready: phaseKind = .ready
            case .swimming: phaseKind = .swimming
            case .calculating: phaseKind = .calculating
            case .resting: phaseKind = .resting
            }
        }

        return WatchLiveSnapshot(
            isWorkoutActive: isWorkoutActive,
            isPaused: isPaused,
            isDebugModeEnabled: settings.isDebugModeEnabled,
            pool: settings.pool,
            elapsed: elapsed,
            totalDistance: engine.totalDistance,
            totalLaps: engine.totalLaps,
            currentHeartRate: heartRateTracker.currentHeartRate,
            currentZone: heartRateTracker.currentZone,
            phaseKind: phaseKind,
            lapsInCurrentSet: engine.lapsInCurrentSet,
            lastSet: engine.lastCompletedSet,
            bestPacePer100: engine.bestPacePer100,
            completedSetCount: engine.completedSets.count,
            recordedSampleCount: recordedSampleCount
        )
    }

    private func pushSnapshot(force: Bool) {
        if !force, abs(elapsed - lastSnapshotPushTime) < 1.0 {
            return
        }
        lastSnapshotPushTime = elapsed
        bridge.send(.watchStateSnapshot(makeSnapshot()))
    }

    private func showNotice(_ text: String) {
        statusNotice = text
        noticeClearTask?.cancel()
        noticeClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3.0))
            guard !Task.isCancelled else { return }
            self?.statusNotice = nil
        }
    }
}

private final nonisolated class ElapsedClockBox: @unchecked Sendable {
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
