import Foundation
import HealthKit
import ObjCExceptionCatcher
import SwimCore
import SwimHealthKit
import Testing

@Suite("HealthKit workout events")
struct HealthKitWorkoutEventTests {
    private let workoutStart = Date(timeIntervalSinceReferenceDate: 0)

    @Test("HealthKit accepts the events for a set ended by a wall finish")
    func healthKitAcceptsEventsForWallFinishSet() throws {
        var engine = SetTimingEngine(pool: PoolConfiguration(length: 25, unit: .yards))
        engine.handleRawEvent(
            RawSwimEvent(kind: .lap, startElapsed: 28.0, endElapsed: 28.0, recordedAtElapsed: 28.2, strokeStyle: .freestyle)
        )
        engine.recordSetFinish(
            SetFinishDetection(
                spikeElapsed: 55.0,
                peakAcceleration: 4.5,
                stillnessStartElapsed: 55.3,
                detectedAtElapsed: 57.3,
                stillnessMotion: 0.05,
                spikeThreshold: 2.5,
                stillnessMotionLimit: 0.15
            )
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
