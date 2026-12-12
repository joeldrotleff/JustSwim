import Foundation
@testable import SwimCore
import Testing

@Suite("Set Timing Engine")
struct SetTimingEngineTests {
    @Test("Snaps elapsed start times to nearest 15 second mark")
    func snapsStartTimesToNearest15Seconds() {
        #expect(SetTimingEngine.snapToNearest15Seconds(0.0) == 0.0)
        #expect(SetTimingEngine.snapToNearest15Seconds(2.3) == 0.0)
        #expect(SetTimingEngine.snapToNearest15Seconds(7.4) == 0.0)
        #expect(SetTimingEngine.snapToNearest15Seconds(7.6) == 15.0)
        #expect(SetTimingEngine.snapToNearest15Seconds(29.1) == 30.0)
        #expect(SetTimingEngine.snapToNearest15Seconds(61.8) == 60.0)
        #expect(SetTimingEngine.snapToNearest15Seconds(1402.0) == 1395.0)
        #expect(SetTimingEngine.snapToNearest15Seconds(1403.0) == 1410.0)
    }

    @Test("Evaluates 15 second traffic light countdown sequence: 28s red, 29s yellow, 30s green + Go")
    func evaluatesTrafficLightCountdownSequence() {
        #expect(IntervalCountdownState.evaluate(elapsed: 0.0).isVisible == false)
        #expect(IntervalCountdownState.evaluate(elapsed: 25.9).isVisible == false)

        let fourBefore = IntervalCountdownState.evaluate(elapsed: 26.0)
        #expect(fourBefore.isVisible == true)
        #expect(fourBefore.litLight == .none)

        let threeBefore = IntervalCountdownState.evaluate(elapsed: 27.5)
        #expect(threeBefore.isVisible == true)
        #expect(threeBefore.litLight == .none)

        let at28 = IntervalCountdownState.evaluate(elapsed: 28.0)
        #expect(at28.litLight == .red)
        #expect(at28.isRedLit == true)
        #expect(at28.isYellowLit == false)
        #expect(at28.showsGoText == false)

        let at29 = IntervalCountdownState.evaluate(elapsed: 29.0)
        #expect(at29.litLight == .yellow)
        #expect(at29.isYellowLit == true)
        #expect(at29.isRedLit == false)
        #expect(at29.showsGoText == false)

        let at30 = IntervalCountdownState.evaluate(elapsed: 30.0)
        #expect(at30.isVisible == true)
        #expect(at30.litLight == .green)
        #expect(at30.isGreenLit == true)
        #expect(at30.showsGoText == true)

        let afterHold = IntervalCountdownState.evaluate(elapsed: 31.6)
        #expect(afterHold.isVisible == false)
    }

    @Test("Formats signed Apple duration deltas cleanly")
    func formatsSignedDurationDeltas() {
        #expect(SwimFormatting.formatSignedDelta(0.3) == "+0.3s")
        #expect(SwimFormatting.formatSignedDelta(-1.2) == "-1.2s")
        #expect(SwimFormatting.formatSignedDelta(0.02) == "0.0s")
        #expect(SwimFormatting.formatSignedDelta(-0.02) == "0.0s")
    }

    @Test("Uses accelerometer push-off clue to snap start correctly even with late Apple start")
    func usesAccelerometerPushOffClueForStart() {
        var engine = SetTimingEngine(pool: PoolConfiguration(length: 25, unit: .yards))

        engine.recordPushOffCandidate(
            PushOffCandidate(
                elapsed: 15.2,
                peakAcceleration: 2.5,
                thresholdUsed: 2.0,
                accepted: true,
                source: .accelerometer
            )
        )
        #expect(engine.phase == .swimming(lapsInCurrentSet: 0, setStartElapsed: 15.2))

        engine.handleRawEvent(
            RawSwimEvent(kind: .lap, startElapsed: 23.4, endElapsed: 44.0, recordedAtElapsed: 44.2, strokeStyle: .freestyle)
        )
        engine.handleRawEvent(
            RawSwimEvent(kind: .lap, startElapsed: 44.0, endElapsed: 72.5, recordedAtElapsed: 72.8, strokeStyle: .freestyle)
        )
        engine.recordWallTapCandidate(
            WallTapCandidate(elapsed: 70.0, peakAcceleration: 4.4, thresholdUsed: 3.2, accepted: true, source: .accelerometer)
        )

        let result = engine.handleRawEvent(
            RawSwimEvent(kind: .segment, startElapsed: 23.4, endElapsed: 72.5, recordedAtElapsed: 72.9, strokeStyle: .freestyle)
        )

        let set = result?.completedSet
        #expect(set?.adjustedStartElapsed == 15.0)
        #expect(set?.adjustedEndElapsed == 70.0)
        #expect(set?.adjustedDuration == 55.0)
        #expect(set?.startResolution == .accelerometerSnapped15s)
        #expect(set?.pushOffClueElapsed == 15.2)
        #expect(set?.appleDuration == 49.1)
        #expect(SwimFormatting.formatSignedDelta(set?.appleDurationDelta ?? 0) == "-5.9s")
    }

    @Test("Side buttons explicit set end matches nearest accelerometer wall tap")
    func sideButtonsMatchNearestAccelerometerTap() {
        var engine = SetTimingEngine(pool: PoolConfiguration(length: 25, unit: .yards))

        engine.recordPushOffCandidate(
            PushOffCandidate(elapsed: 0.2, peakAcceleration: 2.4, thresholdUsed: 2.0, accepted: true, source: .accelerometer)
        )
        engine.handleRawEvent(
            RawSwimEvent(kind: .lap, startElapsed: 2.0, endElapsed: 27.0, recordedAtElapsed: 27.2, strokeStyle: .freestyle)
        )
        engine.recordWallTapCandidate(
            WallTapCandidate(elapsed: 27.1, peakAcceleration: 3.5, thresholdUsed: 3.2, accepted: true, source: .accelerometer)
        )
        engine.handleRawEvent(
            RawSwimEvent(kind: .lap, startElapsed: 27.0, endElapsed: 56.5, recordedAtElapsed: 56.6, strokeStyle: .freestyle)
        )
        engine.recordWallTapCandidate(
            WallTapCandidate(elapsed: 55.0, peakAcceleration: 4.8, thresholdUsed: 3.2, accepted: true, source: .accelerometer)
        )
        engine.recordExplicitSetEnd(at: 56.4)

        #expect(engine.phase == .calculating(cueElapsed: 56.4, lapsInCurrentSet: 2))

        let result = engine.handleRawEvent(
            RawSwimEvent(kind: .segment, startElapsed: 2.0, endElapsed: 58.3, recordedAtElapsed: 58.4, strokeStyle: .freestyle)
        )

        let set = result?.completedSet
        #expect(set?.adjustedStartElapsed == 0.0)
        #expect(set?.adjustedEndElapsed == 55.0)
        #expect(set?.explicitEndSignalElapsed == 56.4)
        #expect(set?.wallTapElapsed == 55.0)
        #expect(set?.endResolution == .sideButtonMatchedTap)
        #expect(set?.usedFallbackEndTime == false)
        #expect(SwimFormatting.formatSignedDelta(set?.appleDurationDelta ?? 0) == "+1.3s")
    }

    @Test("Side buttons without nearby wall tap uses button time and marks tap not detected")
    func sideButtonsWithoutNearbyTapFallsBackToButtonTime() {
        var engine = SetTimingEngine(pool: PoolConfiguration(length: 25, unit: .yards))

        engine.recordPushOff(at: 0.0)
        engine.handleRawEvent(
            RawSwimEvent(kind: .lap, startElapsed: 1.5, endElapsed: 28.0, recordedAtElapsed: 28.1)
        )
        engine.handleRawEvent(
            RawSwimEvent(kind: .lap, startElapsed: 28.0, endElapsed: 57.0, recordedAtElapsed: 57.1)
        )
        engine.recordExplicitSetEnd(at: 55.4)

        let result = engine.handleRawEvent(
            RawSwimEvent(kind: .segment, startElapsed: 1.5, endElapsed: 59.0, recordedAtElapsed: 59.2)
        )

        let set = result?.completedSet
        #expect(set?.adjustedEndElapsed == 55.4)
        #expect(set?.endResolution == .sideButtonFallback)
        #expect(set?.usedFallbackEndTime == true)
    }

    @Test("Calculates equivalent 100 yard pace for 2 x 25y in 55s")
    func calculatesEquivalent100YardPace() {
        let pace = SwimFormatting.equivalentPacePer100(distance: 50, duration: 55.0)
        #expect(pace == 110.0)
        #expect(SwimFormatting.formatPaceWithUnit(pace, unit: .yards) == "1:50/100y")
        #expect(SwimFormatting.formatPaceWithUnit(pace, unit: .meters) == "1:50/100m")
    }

    @Test("Falls back to Apple end time when neither tap nor side buttons occur")
    func fallsBackToAppleEndTimeWhenNoTapDetected() {
        var engine = SetTimingEngine(pool: PoolConfiguration(length: 25, unit: .yards))

        engine.recordPushOff(at: 60.0)
        engine.handleRawEvent(
            RawSwimEvent(kind: .lap, startElapsed: 62.0, endElapsed: 89.0, recordedAtElapsed: 89.5, strokeStyle: .freestyle)
        )
        engine.handleRawEvent(
            RawSwimEvent(kind: .lap, startElapsed: 89.0, endElapsed: 118.0, recordedAtElapsed: 118.5, strokeStyle: .freestyle)
        )

        let result = engine.handleRawEvent(
            RawSwimEvent(kind: .segment, startElapsed: 62.0, endElapsed: 118.0, recordedAtElapsed: 118.6, strokeStyle: .freestyle)
        )

        let set = result?.completedSet
        #expect(set?.adjustedStartElapsed == 60.0)
        #expect(set?.adjustedEndElapsed == 118.0)
        #expect(set?.endResolution == .appleFallback)
        #expect(set?.usedFallbackEndTime == true)
        #expect(set?.wallTapElapsed == nil)
    }

    @Test("Handles zero-duration HealthKit lap markers paired with full segment interval")
    func handlesZeroDurationHealthKitLapsWithSegmentInterval() {
        var engine = SetTimingEngine(pool: PoolConfiguration(length: 25, unit: .yards))

        engine.handleRawEvent(
            RawSwimEvent(kind: .lap, startElapsed: 28.0, endElapsed: 28.0, recordedAtElapsed: 28.2, strokeStyle: .freestyle)
        )
        engine.handleRawEvent(
            RawSwimEvent(kind: .lap, startElapsed: 56.0, endElapsed: 56.0, recordedAtElapsed: 56.2, strokeStyle: .freestyle)
        )
        engine.recordWallTapCandidate(
            WallTapCandidate(elapsed: 55.0, peakAcceleration: 4.5, thresholdUsed: 3.2, accepted: true, source: .accelerometer)
        )

        let result = engine.handleRawEvent(
            RawSwimEvent(kind: .segment, startElapsed: 2.2, endElapsed: 58.0, recordedAtElapsed: 58.1, strokeStyle: .freestyle)
        )

        let set = result?.completedSet
        #expect(set?.appleStartElapsed == 2.2)
        #expect(set?.appleEndElapsed == 58.0)
        #expect(set?.adjustedStartElapsed == 0.0)
        #expect(set?.adjustedEndElapsed == 55.0)
        #expect(set?.adjustedDuration == 55.0)
        #expect(set?.lapCount == 2)
        #expect(result?.adjustedIntervals.count == 3)
        #expect(result?.adjustedIntervals[1].endElapsed == 55.0)
        #expect(result?.adjustedIntervals[1].startElapsed == 55.0)
    }

    @Test("Tracks best 100 unit pace across multiple sets")
    func tracksBestPaceAcrossMultipleSets() {
        var engine = SetTimingEngine(pool: PoolConfiguration(length: 25, unit: .yards))

        engine.handleRawEvent(RawSwimEvent(kind: .lap, startElapsed: 1.0, endElapsed: 30.0, recordedAtElapsed: 30.1))
        engine.handleRawEvent(RawSwimEvent(kind: .lap, startElapsed: 30.0, endElapsed: 60.0, recordedAtElapsed: 60.1))
        engine.recordWallTapCandidate(
            WallTapCandidate(elapsed: 55.0, peakAcceleration: 4.0, thresholdUsed: 3.2, accepted: true, source: .simulated)
        )
        engine.handleRawEvent(RawSwimEvent(kind: .segment, startElapsed: 1.0, endElapsed: 60.0, recordedAtElapsed: 60.2))
        #expect(engine.bestPacePer100 == 110.0)

        engine.handleRawEvent(RawSwimEvent(kind: .lap, startElapsed: 76.0, endElapsed: 100.0, recordedAtElapsed: 100.1))
        engine.handleRawEvent(RawSwimEvent(kind: .lap, startElapsed: 100.0, endElapsed: 127.0, recordedAtElapsed: 127.1))
        engine.recordWallTapCandidate(
            WallTapCandidate(elapsed: 125.0, peakAcceleration: 4.1, thresholdUsed: 3.2, accepted: true, source: .simulated)
        )
        engine.handleRawEvent(RawSwimEvent(kind: .segment, startElapsed: 76.0, endElapsed: 127.0, recordedAtElapsed: 127.2))
        #expect(engine.bestPacePer100 == 100.0)
        #expect(engine.completedSets.count == 2)
    }
}
