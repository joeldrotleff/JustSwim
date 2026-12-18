import Foundation

public enum SwimEventKind: String, Codable, Sendable, Hashable {
    case lap
    case segment
    case pause
    case resume
    case motionPaused
    case motionResumed
    case pauseOrResumeRequest
    case marker
}

public enum SwimStrokeStyle: String, Codable, CaseIterable, Sendable, Hashable {
    case unknown
    case mixed
    case freestyle
    case backstroke
    case breaststroke
    case butterfly
    case kickboard

    public var displayName: String {
        switch self {
        case .unknown: "Unknown"
        case .mixed: "Mixed"
        case .freestyle: "Freestyle"
        case .backstroke: "Backstroke"
        case .breaststroke: "Breaststroke"
        case .butterfly: "Butterfly"
        case .kickboard: "Kickboard"
        }
    }
}

public struct RawSwimEvent: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let kind: SwimEventKind
    public let startElapsed: TimeInterval
    public let endElapsed: TimeInterval
    public let recordedAtElapsed: TimeInterval
    public let strokeStyle: SwimStrokeStyle?
    public let metadataSummary: [String: String]

    public init(
        id: UUID = UUID(),
        kind: SwimEventKind,
        startElapsed: TimeInterval,
        endElapsed: TimeInterval,
        recordedAtElapsed: TimeInterval,
        strokeStyle: SwimStrokeStyle? = nil,
        metadataSummary: [String: String] = [:]
    ) {
        self.id = id
        self.kind = kind
        self.startElapsed = startElapsed
        self.endElapsed = endElapsed
        self.recordedAtElapsed = recordedAtElapsed
        self.strokeStyle = strokeStyle
        self.metadataSummary = metadataSummary
    }

    public var duration: TimeInterval {
        max(0, endElapsed - startElapsed)
    }
}

public struct AccelerometerSample: Codable, Equatable, Sendable {
    public let elapsed: TimeInterval
    public let x: Double
    public let y: Double
    public let z: Double

    public init(elapsed: TimeInterval, x: Double, y: Double, z: Double) {
        self.elapsed = elapsed
        self.x = x
        self.y = y
        self.z = z
    }

    public var magnitude: Double {
        (x * x + y * y + z * z).squareRoot()
    }

    public var dynamicMagnitude: Double {
        abs(magnitude - 1.0)
    }

    public var csvLine: String {
        String(format: "%.3f,%.4f,%.4f,%.4f", elapsed, x, y, z)
    }

    public static let csvHeader = "elapsed,x,y,z"
}

public enum WallTapSource: String, Codable, Sendable, Hashable {
    case accelerometer
    case simulated
}

public struct WallTapCandidate: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let elapsed: TimeInterval
    public let peakAcceleration: Double
    public let thresholdUsed: Double
    public let accepted: Bool
    public let source: WallTapSource

    public init(
        id: UUID = UUID(),
        elapsed: TimeInterval,
        peakAcceleration: Double,
        thresholdUsed: Double,
        accepted: Bool,
        source: WallTapSource
    ) {
        self.id = id
        self.elapsed = elapsed
        self.peakAcceleration = peakAcceleration
        self.thresholdUsed = thresholdUsed
        self.accepted = accepted
        self.source = source
    }
}

public enum SetStartResolution: String, Codable, Sendable, Hashable {
    case appleSnapped15s
    case countdown

    public var displayName: String {
        switch self {
        case .countdown: "3-2-1 countdown GO"
        case .appleSnapped15s: "Apple start + 15s clock"
        }
    }
}

public enum SetEndResolution: String, Codable, Sendable, Hashable {
    case sideButtonMatchedTap
    case sideButtonFallback
    case appleLastLap
    case appleFallback

    public var displayName: String {
        switch self {
        case .sideButtonMatchedTap: "Wall touch before the button press"
        case .sideButtonFallback: "Button press (no wall touch found)"
        case .appleLastLap: "Apple's last lap, which ended before the button press (no wall touch found)"
        case .appleFallback: "Apple's set end (no button press)"
        }
    }
}

public struct CompletedSwimSet: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let setNumber: Int
    public let lapCount: Int
    public let distance: Int
    public let poolUnit: PoolUnit
    public let appleStartElapsed: TimeInterval
    public let appleEndElapsed: TimeInterval
    public let adjustedStartElapsed: TimeInterval
    public let adjustedEndElapsed: TimeInterval
    public let startResolution: SetStartResolution
    public let explicitEndSignalElapsed: TimeInterval?
    public let wallTapElapsed: TimeInterval?
    public let wallTouchPeakAcceleration: Double?
    public let endResolution: SetEndResolution
    public let usedFallbackEndTime: Bool
    public let strokeStyle: SwimStrokeStyle

    public init(
        id: UUID = UUID(),
        setNumber: Int,
        lapCount: Int,
        distance: Int,
        poolUnit: PoolUnit,
        appleStartElapsed: TimeInterval,
        appleEndElapsed: TimeInterval,
        adjustedStartElapsed: TimeInterval,
        adjustedEndElapsed: TimeInterval,
        startResolution: SetStartResolution = .appleSnapped15s,
        explicitEndSignalElapsed: TimeInterval? = nil,
        wallTapElapsed: TimeInterval?,
        wallTouchPeakAcceleration: Double? = nil,
        endResolution: SetEndResolution,
        usedFallbackEndTime: Bool,
        strokeStyle: SwimStrokeStyle
    ) {
        self.id = id
        self.setNumber = setNumber
        self.lapCount = lapCount
        self.distance = distance
        self.poolUnit = poolUnit
        self.appleStartElapsed = appleStartElapsed
        self.appleEndElapsed = appleEndElapsed
        self.adjustedStartElapsed = adjustedStartElapsed
        self.adjustedEndElapsed = adjustedEndElapsed
        self.startResolution = startResolution
        self.explicitEndSignalElapsed = explicitEndSignalElapsed
        self.wallTapElapsed = wallTapElapsed
        self.wallTouchPeakAcceleration = wallTouchPeakAcceleration
        self.endResolution = endResolution
        self.usedFallbackEndTime = usedFallbackEndTime
        self.strokeStyle = strokeStyle
    }

    public var appleDuration: TimeInterval {
        max(0, appleEndElapsed - appleStartElapsed)
    }

    public var adjustedDuration: TimeInterval {
        max(0, adjustedEndElapsed - adjustedStartElapsed)
    }

    public var pacePer100: TimeInterval? {
        SwimFormatting.equivalentPacePer100(distance: distance, duration: adjustedDuration)
    }

    public var applePacePer100: TimeInterval? {
        SwimFormatting.equivalentPacePer100(distance: distance, duration: appleDuration)
    }
}

public struct HeartRateZoneSummary: Codable, Equatable, Sendable, Identifiable {
    public let zone: Int
    public let lowerBoundBPM: Int
    public let upperBoundBPM: Int
    public var secondsInZone: TimeInterval

    public var id: Int { zone }

    public init(
        zone: Int,
        lowerBoundBPM: Int,
        upperBoundBPM: Int,
        secondsInZone: TimeInterval = 0
    ) {
        self.zone = zone
        self.lowerBoundBPM = lowerBoundBPM
        self.upperBoundBPM = upperBoundBPM
        self.secondsInZone = secondsInZone
    }
}

public struct SwimSettings: Codable, Equatable, Sendable {
    public var pool: PoolConfiguration
    public var maxHeartRateOverride: Int?
    public var restingHeartRateOverride: Int?

    public init(
        pool: PoolConfiguration = .defaultPool,
        maxHeartRateOverride: Int? = nil,
        restingHeartRateOverride: Int? = nil
    ) {
        self.pool = pool
        self.maxHeartRateOverride = maxHeartRateOverride
        self.restingHeartRateOverride = restingHeartRateOverride
    }

    public static let `default` = SwimSettings()

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = SwimSettings.default
        pool = try container.decodeIfPresent(PoolConfiguration.self, forKey: .pool) ?? defaults.pool
        maxHeartRateOverride = try container.decodeIfPresent(Int.self, forKey: .maxHeartRateOverride)
        restingHeartRateOverride = try container.decodeIfPresent(Int.self, forKey: .restingHeartRateOverride)
    }
}

public struct WorkoutDebugRecord: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let startedAt: Date
    public let endedAt: Date
    public let totalElapsed: TimeInterval
    public let pool: PoolConfiguration
    public let sets: [CompletedSwimSet]
    public let rawEvents: [RawSwimEvent]
    public let accelerometerSamples: [AccelerometerSample]
    public let recordedSampleCount: Int
    public let heartRateZones: [HeartRateZoneSummary]
    public let averageHeartRate: Double?
    public let activeCalories: Double
    public let settingsSnapshot: SwimSettings

    public init(
        id: UUID = UUID(),
        startedAt: Date,
        endedAt: Date,
        totalElapsed: TimeInterval,
        pool: PoolConfiguration,
        sets: [CompletedSwimSet],
        rawEvents: [RawSwimEvent],
        accelerometerSamples: [AccelerometerSample],
        recordedSampleCount: Int? = nil,
        heartRateZones: [HeartRateZoneSummary],
        averageHeartRate: Double?,
        activeCalories: Double,
        settingsSnapshot: SwimSettings
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.totalElapsed = totalElapsed
        self.pool = pool
        self.sets = sets
        self.rawEvents = rawEvents
        self.accelerometerSamples = accelerometerSamples
        self.recordedSampleCount = recordedSampleCount ?? accelerometerSamples.count
        self.heartRateZones = heartRateZones
        self.averageHeartRate = averageHeartRate
        self.activeCalories = activeCalories
        self.settingsSnapshot = settingsSnapshot
    }

    public var totalLaps: Int {
        sets.reduce(0) { $0 + $1.lapCount }
    }

    public var totalDistance: Int {
        sets.reduce(0) { $0 + $1.distance }
    }

    public var bestPacePer100: TimeInterval? {
        sets.compactMap(\.pacePer100).min()
    }

    public var swimmingTime: TimeInterval {
        sets.reduce(0) { $0 + $1.adjustedDuration }
    }
}
