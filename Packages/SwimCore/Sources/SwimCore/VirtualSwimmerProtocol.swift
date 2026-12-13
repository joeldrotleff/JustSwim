import Foundation

public enum VirtualSwimmerScenario: String, Codable, CaseIterable, Sendable, Identifiable {
    case fiftyYardTapAndSideButtons
    case lateAppleStartWithPushOff
    case hundredYardWithTap
    case fiftyYardMissedTap

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .fiftyYardTapAndSideButtons: "2 × 25 Tap + Side Buttons"
        case .lateAppleStartWithPushOff: "2 × 25 Long Underwater Glide"
        case .hundredYardWithTap: "4 × 25 Hands-Free Wall Tap"
        case .fiftyYardMissedTap: "2 × 25 Tap Not Detected"
        }
    }

    public var subtitle: String {
        switch self {
        case .fiftyYardTapAndSideButtons:
            "Counts down traffic lights to :15, detects push-off accel, wall tap, then side buttons match nearest tap."
        case .lateAppleStartWithPushOff:
            "Pushes off at 15s mark with 8s underwater glide; accel clue snaps start correctly despite late Apple start."
        case .hundredYardWithTap:
            "4 laps finished by hands-free wall tap, then Apple finishes set 3s later."
        case .fiftyYardMissedTap:
            "2 laps with no wall tap or side button press; falls back to Apple end time."
        }
    }
}

public enum VirtualSwimmerCommand: Codable, Equatable, Sendable {
    case startWorkout
    case pauseWorkout
    case resumeWorkout
    case endWorkout
    case pushOff
    case completeLap(stroke: SwimStrokeStyle)
    case tapWall(peakAcceleration: Double)
    case pressSideButtonsEndSet
    case pressActionButton
    case appleEndSet
    case setHeartRate(Double)
    case advanceClock(seconds: TimeInterval)
    case runScenario(VirtualSwimmerScenario)
}

public struct WatchLiveSnapshot: Codable, Equatable, Sendable {
    public let isWorkoutActive: Bool
    public let isPaused: Bool
    public let isDebugModeEnabled: Bool
    public let pool: PoolConfiguration
    public let elapsed: TimeInterval
    public let totalDistance: Int
    public let totalLaps: Int
    public let currentHeartRate: Double?
    public let currentZone: Int?
    public let phaseKind: WatchPhaseKind
    public let lapsInCurrentSet: Int
    public let lastSet: CompletedSwimSet?
    public let bestPacePer100: TimeInterval?
    public let completedSetCount: Int
    public let recordedSampleCount: Int

    public init(
        isWorkoutActive: Bool,
        isPaused: Bool,
        isDebugModeEnabled: Bool,
        pool: PoolConfiguration,
        elapsed: TimeInterval,
        totalDistance: Int,
        totalLaps: Int,
        currentHeartRate: Double?,
        currentZone: Int?,
        phaseKind: WatchPhaseKind,
        lapsInCurrentSet: Int,
        lastSet: CompletedSwimSet?,
        bestPacePer100: TimeInterval?,
        completedSetCount: Int,
        recordedSampleCount: Int = 0
    ) {
        self.isWorkoutActive = isWorkoutActive
        self.isPaused = isPaused
        self.isDebugModeEnabled = isDebugModeEnabled
        self.pool = pool
        self.elapsed = elapsed
        self.totalDistance = totalDistance
        self.totalLaps = totalLaps
        self.currentHeartRate = currentHeartRate
        self.currentZone = currentZone
        self.phaseKind = phaseKind
        self.lapsInCurrentSet = lapsInCurrentSet
        self.lastSet = lastSet
        self.bestPacePer100 = bestPacePer100
        self.completedSetCount = completedSetCount
        self.recordedSampleCount = recordedSampleCount
    }
}

public enum WatchPhaseKind: String, Codable, Equatable, Sendable {
    case idle
    case ready
    case swimming
    case calculating
    case resting
}

public enum WatchBridgeMessage: Codable, Equatable, Sendable {
    case updateSettings(SwimSettings)
    case virtualSwimmerCommand(VirtualSwimmerCommand)
    case watchStateSnapshot(WatchLiveSnapshot)
    case completedWorkout(WorkoutDebugRecord)
    case requestState
}

public enum WatchBridgeCodec {
    public static let messagePayloadKey = "justSwimBridgePayload"
    public static let settingsContextKey = "justSwimSettings"
    public static let sensorFileWorkoutIDKey = "justSwimSensorWorkoutID"
    public static let sensorFileSampleCountKey = "justSwimSensorSampleCount"
    public static let fileKindKey = "justSwimFileKind"
    public static let fileKindSensorCSV = "sensorCSV"
    public static let fileKindWorkoutJSON = "workoutJSON"

    public static func encode(_ message: WatchBridgeMessage) throws -> Data {
        try JSONEncoder().encode(message)
    }

    public static func decode(_ data: Data) throws -> WatchBridgeMessage {
        try JSONDecoder().decode(WatchBridgeMessage.self, from: data)
    }
}
