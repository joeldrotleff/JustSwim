import Foundation
import HealthKit
import SwimCore

@MainActor
final class HealthKitSwimController: NSObject {
    var onRawEvent: ((RawSwimEvent) -> Void)?
    var onHeartRateUpdate: ((Double) -> Void)?
    var onActiveCaloriesUpdate: ((Double) -> Void)?
    var onSessionRunning: (() -> Void)?
    var onSessionError: ((String) -> Void)?

    private let healthStore = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var workoutStartDate: Date?
    private var completedPauseIntervals: [(start: Date, end: Date)] = []
    private var activePauseStart: Date?
    private var hasRequestedAuthorization = false

    var isAuthorizedOrAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    var liveElapsedTime: TimeInterval? {
        builder?.elapsedTime
    }

    func requestAuthorizationIfNeeded() async throws {
        guard HKHealthStore.isHealthDataAvailable(), !hasRequestedAuthorization else { return }
        hasRequestedAuthorization = true

        let typesToShare: Set<HKSampleType> = [
            HKQuantityType.workoutType(),
            HKQuantityType(.distanceSwimming),
            HKQuantityType(.swimmingStrokeCount),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.heartRate),
        ]
        var typesToRead: Set<HKObjectType> = [
            HKQuantityType.workoutType(),
            HKQuantityType(.heartRate),
            HKQuantityType(.restingHeartRate),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.distanceSwimming),
            HKQuantityType(.swimmingStrokeCount),
        ]
        if let dob = HKObjectType.characteristicType(forIdentifier: .dateOfBirth) {
            typesToRead.insert(dob)
        }
        try await healthStore.requestAuthorization(toShare: typesToShare, read: typesToRead)
    }

    func buildHeartRateZoneTracker(settings: SwimSettings) async -> HeartRateZoneTracker {
        let restingOverride = settings.restingHeartRateOverride
        let maxOverride = settings.maxHeartRateOverride

        if restingOverride == nil, maxOverride == nil, #available(watchOS 27.0, *) {
            if let config = try? await healthStore.preferredWorkoutZoneConfiguration(
                for: HKQuantityType(.heartRate)
            ) {
                let bpmUnit = HKUnit.count().unitDivided(by: .minute())
                let mapped = config.zones.sorted { $0.index < $1.index }.enumerated().map { idx, zone in
                    let minBPM = Int((zone.minimum?.doubleValue(for: bpmUnit) ?? 0).rounded())
                    let maxBPM = Int((zone.maximum?.doubleValue(for: bpmUnit) ?? 200).rounded())
                    return HeartRateZoneSummary(
                        zone: idx + 1,
                        lowerBoundBPM: minBPM,
                        upperBoundBPM: maxBPM
                    )
                }
                if mapped.count == 5 {
                    let estimatedMax = mapped.last?.upperBoundBPM ?? 190
                    return HeartRateZoneTracker(
                        zones: mapped,
                        restingHeartRate: 60,
                        maxHeartRate: max(estimatedMax, 160)
                    )
                }
            }
        }

        let resting: Int
        if let restingOverride {
            resting = restingOverride
        } else {
            resting = await fetchLatestRestingHeartRate() ?? 60
        }
        let maxHR = maxOverride ?? fetchEstimatedMaxHeartRateFromDOB() ?? 190
        return HeartRateZoneTracker(restingHeartRate: resting, maxHeartRate: maxHR)
    }

    func startPoolSwim(pool: PoolConfiguration) async throws -> Date {
        try await requestAuthorizationIfNeeded()

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .swimming
        configuration.swimmingLocationType = .pool
        let hkUnit: HKUnit = pool.unit == .yards ? .yard() : .meter()
        let lapLengthQuantity = HKQuantity(unit: hkUnit, doubleValue: Double(pool.length))
        configuration.lapLength = lapLengthQuantity

        let newSession = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
        let newBuilder = newSession.associatedWorkoutBuilder()

        newBuilder.shouldCollectWorkoutEvents = false
        newBuilder.dataSource = HKLiveWorkoutDataSource(
            healthStore: healthStore,
            workoutConfiguration: configuration
        )
        newSession.delegate = self
        newBuilder.delegate = self

        let startDate = Date()
        session = newSession
        builder = newBuilder
        workoutStartDate = startDate
        completedPauseIntervals = []
        activePauseStart = nil

        newSession.startActivity(with: startDate)
        try await newBuilder.beginCollection(at: startDate)
        try? await newBuilder.addMetadata([
            HKMetadataKeySwimmingLocationType: HKWorkoutSwimmingLocationType.pool.rawValue,
            HKMetadataKeyLapLength: lapLengthQuantity,
        ])
        return startDate
    }

    func pause() {
        guard let session, let builder else { return }
        let now = Date()
        activePauseStart = now
        session.pause()
        let event = HKWorkoutEvent(
            type: .pause,
            dateInterval: DateInterval(start: now, duration: 0),
            metadata: nil
        )
        Task {
            try? await builder.addWorkoutEvents([event])
        }
    }

    func resume() {
        guard let session, let builder else { return }
        let now = Date()
        if let pauseStart = activePauseStart {
            completedPauseIntervals.append((start: pauseStart, end: now))
            activePauseStart = nil
        }
        session.resume()
        let event = HKWorkoutEvent(
            type: .resume,
            dateInterval: DateInterval(start: now, duration: 0),
            metadata: nil
        )
        Task {
            try? await builder.addWorkoutEvents([event])
        }
    }

    func addAdjustedIntervals(_ intervals: [AdjustedWorkoutInterval]) {
        guard let builder, let workoutStartDate else { return }
        let now = Date()

        let hkEvents: [HKWorkoutEvent] = intervals.compactMap { interval in
            let eventType: HKWorkoutEventType
            switch interval.kind {
            case .lap: eventType = .lap
            case .segment: eventType = .segment
            default: return nil
            }

            let startDate = max(workoutStartDate, min(now, date(forElapsed: interval.startElapsed)))
            let endDate = max(startDate, min(now, date(forElapsed: interval.endElapsed)))
            let metadata: [String: Any] = [
                HKMetadataKeySwimmingStrokeStyle: Self.hkStrokeStyle(from: interval.strokeStyle).rawValue,
            ]
            return HKWorkoutEvent(
                type: eventType,
                dateInterval: DateInterval(start: startDate, end: endDate),
                metadata: metadata
            )
        }

        guard !hkEvents.isEmpty else { return }
        Task {
            do {
                try await builder.addWorkoutEvents(hkEvents)
            } catch {
                self.onSessionError?("Event write failed: \(error.localizedDescription)")
            }
        }
    }

    func end() async -> Bool {
        guard let session, let builder else { return false }
        let endDate = Date()
        if let pauseStart = activePauseStart {
            completedPauseIntervals.append((start: pauseStart, end: endDate))
            activePauseStart = nil
        }
        session.end()
        do {
            try await builder.endCollection(at: endDate)
            _ = try await builder.finishWorkout()
            cleanupSession()
            return true
        } catch {
            onSessionError?("Workout save error: \(error.localizedDescription)")
            cleanupSession()
            return false
        }
    }

    func recoverActiveWorkoutIfNeeded() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        do {
            guard let recovered = try await healthStore.recoverActiveWorkoutSession() else {
                return false
            }
            let recoveredBuilder = recovered.associatedWorkoutBuilder()
            recoveredBuilder.shouldCollectWorkoutEvents = false
            recovered.delegate = self
            recoveredBuilder.delegate = self
            session = recovered
            builder = recoveredBuilder
            workoutStartDate = recovered.startDate ?? Date()
            return true
        } catch {
            return false
        }
    }

    private func cleanupSession() {
        session = nil
        builder = nil
        workoutStartDate = nil
        completedPauseIntervals = []
        activePauseStart = nil
    }

    private func elapsed(at date: Date) -> TimeInterval {
        if let builder {
            return max(0, builder.elapsedTime(at: date))
        }
        guard let workoutStartDate else { return 0 }
        var paused: TimeInterval = 0
        for interval in completedPauseIntervals where interval.start < date {
            paused += min(date, interval.end).timeIntervalSince(interval.start)
        }
        if let activePauseStart, activePauseStart < date {
            paused += date.timeIntervalSince(activePauseStart)
        }
        return max(0, date.timeIntervalSince(workoutStartDate) - paused)
    }

    private func date(forElapsed targetElapsed: TimeInterval) -> Date {
        guard let workoutStartDate else { return Date() }
        var candidate = workoutStartDate.addingTimeInterval(max(0, targetElapsed))
        for interval in completedPauseIntervals {
            if interval.start <= candidate {
                candidate = candidate.addingTimeInterval(interval.end.timeIntervalSince(interval.start))
            }
        }
        return candidate
    }

    private func fetchEstimatedMaxHeartRateFromDOB() -> Int? {
        guard let dobComponents = try? healthStore.dateOfBirthComponents(),
              let birthDate = Calendar.current.date(from: dobComponents)
        else {
            return nil
        }
        let ageComponents = Calendar.current.dateComponents([.year], from: birthDate, to: Date())
        guard let age = ageComponents.year, age > 10, age < 110 else { return nil }
        return 220 - age
    }

    private func fetchLatestRestingHeartRate() async -> Int? {
        let type = HKQuantityType(.restingHeartRate)
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: type,
                predicate: nil,
                limit: 1,
                sortDescriptors: [sort]
            ) { _, samples, _ in
                let bpmUnit = HKUnit.count().unitDivided(by: .minute())
                if let sample = samples?.first as? HKQuantitySample {
                    continuation.resume(returning: Int(sample.quantity.doubleValue(for: bpmUnit).rounded()))
                } else {
                    continuation.resume(returning: nil)
                }
            }
            healthStore.execute(query)
        }
    }

    private nonisolated static func swimEventKind(from type: HKWorkoutEventType) -> SwimEventKind? {
        switch type {
        case .lap: .lap
        case .segment: .segment
        case .pause: .pause
        case .resume: .resume
        case .motionPaused: .motionPaused
        case .motionResumed: .motionResumed
        case .pauseOrResumeRequest: .pauseOrResumeRequest
        case .marker: .marker
        @unknown default: nil
        }
    }

    private nonisolated static func strokeStyle(from metadata: [String: Any]?) -> SwimStrokeStyle? {
        guard let raw = metadata?[HKMetadataKeySwimmingStrokeStyle] as? NSNumber,
              let hkStroke = HKSwimmingStrokeStyle(rawValue: raw.intValue)
        else {
            return nil
        }
        switch hkStroke {
        case .unknown: return .unknown
        case .mixed: return .mixed
        case .freestyle: return .freestyle
        case .backstroke: return .backstroke
        case .breaststroke: return .breaststroke
        case .butterfly: return .butterfly
        case .kickboard: return .kickboard
        @unknown default: return .unknown
        }
    }

    private nonisolated static func hkStrokeStyle(from stroke: SwimStrokeStyle) -> HKSwimmingStrokeStyle {
        switch stroke {
        case .unknown: .unknown
        case .mixed: .mixed
        case .freestyle: .freestyle
        case .backstroke: .backstroke
        case .breaststroke: .breaststroke
        case .butterfly: .butterfly
        case .kickboard: .kickboard
        }
    }

    private nonisolated static func stringifyMetadata(_ metadata: [String: Any]?) -> [String: String] {
        guard let metadata else { return [:] }
        var summary: [String: String] = [:]
        for (key, value) in metadata {
            summary[key] = String(describing: value)
        }
        return summary
    }
}

extension HealthKitSwimController: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(
        _: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from _: HKWorkoutSessionState,
        date _: Date
    ) {
        if toState == .running {
            Task { @MainActor [weak self] in
                self?.onSessionRunning?()
            }
        }
    }

    nonisolated func workoutSession(_: HKWorkoutSession, didFailWithError error: any Error) {
        let message = error.localizedDescription
        Task { @MainActor [weak self] in
            self?.onSessionError?(message)
        }
    }

    nonisolated func workoutSession(_: HKWorkoutSession, didGenerate event: HKWorkoutEvent) {
        guard let kind = Self.swimEventKind(from: event.type) else { return }
        let interval = event.dateInterval
        let stroke = Self.strokeStyle(from: event.metadata)
        let metadataSummary = Self.stringifyMetadata(event.metadata)
        let reportedAt = Date()

        Task { @MainActor [weak self] in
            guard let self else { return }
            let startElapsed = self.elapsed(at: interval.start)
            let endElapsed = self.elapsed(at: interval.end)
            let recordedElapsed = self.elapsed(at: reportedAt)
            let rawEvent = RawSwimEvent(
                kind: kind,
                startElapsed: startElapsed,
                endElapsed: endElapsed,
                recordedAtElapsed: recordedElapsed,
                strokeStyle: stroke,
                metadataSummary: metadataSummary
            )
            self.onRawEvent?(rawEvent)
        }
    }
}

extension HealthKitSwimController: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(
        _ workoutBuilder: HKLiveWorkoutBuilder,
        didCollectDataOf collectedTypes: Set<HKSampleType>
    ) {
        let hrType = HKQuantityType(.heartRate)
        let energyType = HKQuantityType(.activeEnergyBurned)

        var latestHR: Double?
        if collectedTypes.contains(hrType),
           let stats = workoutBuilder.statistics(for: hrType),
           let quantity = stats.mostRecentQuantity()
        {
            latestHR = quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        }

        var latestCalories: Double?
        if collectedTypes.contains(energyType),
           let stats = workoutBuilder.statistics(for: energyType),
           let quantity = stats.sumQuantity()
        {
            latestCalories = quantity.doubleValue(for: .kilocalorie())
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            if let latestHR {
                self.onHeartRateUpdate?(latestHR)
            }
            if let latestCalories {
                self.onActiveCaloriesUpdate?(latestCalories)
            }
        }
    }
}
