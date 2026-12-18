import Foundation
import HealthKit
import ObjCExceptionCatcher
import SwimCore
import SwimHealthKit
import Testing

@Suite("HealthKit workout events")
struct HealthKitWorkoutEventTests {
    private let workoutStart = Date(timeIntervalSinceReferenceDate: 0)

    @Test("HealthKit accepts the events for a set ended at a wall touch")
    func healthKitAcceptsEventsForWallTouchSet() throws {
        var engine = SetTimingEngine(pool: PoolConfiguration(length: 25, unit: .yards))
        engine.handleRawEvent(
            RawSwimEvent(kind: .lap, startElapsed: 28.0, endElapsed: 28.0, recordedAtElapsed: 28.2, strokeStyle: .freestyle)
        )
        engine.endSet(
            pressedAt: 56.0,
            wallTouch: WallTapCandidate(elapsed: 55.0, peakAcceleration: 4.5, thresholdUsed: 2.5, accepted: true, source: .accelerometer)
        )
        let setResult = engine.handleRawEvent(
            RawSwimEvent(kind: .segment, startElapsed: 2.2, endElapsed: 58.0, recordedAtElapsed: 58.1, strokeStyle: .freestyle)
        )
        let result = try #require(setResult)

        let events = try result.adjustedIntervals.compactMap(makeEvent)

        #expect(events.map(\.type) == [.lap, .segment])
    }

    @Test("HealthKit accepts a lap with no duration")
    func healthKitAcceptsZeroLengthLap() throws {
        let lap = AdjustedWorkoutInterval(kind: .lap, startElapsed: 30, endElapsed: 30, strokeStyle: .butterfly)

        let event = try #require(try makeEvent(lap))

        #expect(event.metadata?[HKMetadataKeySwimmingStrokeStyle] as? Int == HKSwimmingStrokeStyle.butterfly.rawValue)
    }

    @Test("A set with no duration is left out instead of sent to HealthKit")
    func zeroLengthSetIsLeftOut() throws {
        let segment = AdjustedWorkoutInterval(kind: .segment, startElapsed: 30, endElapsed: 30, strokeStyle: .freestyle)

        #expect(try makeEvent(segment) == nil)
    }

    @Test("The workout's average speed counts only the corrected set times, not the rest between sets")
    func averageSwimmingSpeedLeavesOutRest() throws {
        let record = WorkoutDebugRecord(
            startedAt: workoutStart,
            endedAt: workoutStart.addingTimeInterval(600),
            totalElapsed: 600,
            pool: PoolConfiguration(length: 25, unit: .yards),
            sets: [swimSet(yards: 50, from: 0, to: 48), swimSet(yards: 100, from: 200, to: 302)],
            rawEvents: [],
            accelerometerSamples: [],
            heartRateZones: [],
            averageHeartRate: nil,
            activeCalories: 0,
            settingsSnapshot: .default
        )

        let speed = try #require(record.averageSwimmingSpeed)

        #expect(speed.doubleValue(for: HKUnit.yard().unitDivided(by: .second())) == 1.0)
    }

    private func swimSet(yards: Int, from start: TimeInterval, to end: TimeInterval) -> CompletedSwimSet {
        CompletedSwimSet(
            setNumber: 1,
            lapCount: yards / 25,
            distance: yards,
            poolUnit: .yards,
            appleStartElapsed: start,
            appleEndElapsed: end,
            adjustedStartElapsed: start,
            adjustedEndElapsed: end,
            wallTapElapsed: end,
            endResolution: .sideButtonMatchedTap,
            usedFallbackEndTime: false,
            strokeStyle: .freestyle
        )
    }

    private func makeEvent(_ interval: AdjustedWorkoutInterval) throws -> HKWorkoutEvent? {
        var event: HKWorkoutEvent?
        let exception = CatchObjCException {
            event = interval.healthKitEvent(
                start: workoutStart.addingTimeInterval(interval.startElapsed),
                end: workoutStart.addingTimeInterval(interval.endElapsed)
            )
        }
        if let exception {
            throw HealthKitRejectedEvent(reason: exception.reason ?? exception.name.rawValue)
        }
        return event
    }
}

private struct HealthKitRejectedEvent: Error, CustomStringConvertible {
    let reason: String
    var description: String { "HealthKit rejected the event: \(reason)" }
}
