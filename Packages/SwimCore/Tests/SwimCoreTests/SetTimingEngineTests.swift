import Foundation
@testable import SwimCore
import Testing

@Suite("Set Timing Engine")
struct SetTimingEngineTests {
    private let pool = PoolConfiguration(length: 25, unit: .yards)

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

    @Test("Calculates equivalent 100 yard pace for 2 x 25y in 55s")
    func calculatesEquivalent100YardPace() {
        let pace = SwimFormatting.equivalentPacePer100(distance: 50, duration: 55.0)
        #expect(pace == 110.0)
        #expect(SwimFormatting.formatPaceWithUnit(pace, unit: .yards) == "1:50/100y")
        #expect(SwimFormatting.formatPaceWithUnit(pace, unit: .meters) == "1:50/100m")
    }

    @Test("A workout starts resting")
    func workoutStartsResting() {
        let engine = SetTimingEngine(pool: pool)

        #expect(engine.mode == .resting)
    }

    @Test("A button press ends the set at the wall touch and shows an estimate until Apple's last lap")
    func buttonPressEndsSetAtWallTouch() {
        var engine = SetTimingEngine(pool: pool)
        engine.startSet(at: 0.0)
        engine.handleRawEvent(lap(start: 2.0, end: 27.0))

        engine.endSet(pressedAt: 56.5, wallTouch: touch(at: 55.0))

        #expect(engine.mode == .resting)
        #expect(engine.estimatedSet?.lapCount == 2)
        #expect(engine.estimatedSet?.adjustedEndElapsed == 55.0)
        #expect(engine.completedSets.isEmpty)

        let set = engine.handleRawEvent(lap(start: 27.0, end: 56.0))?.completedSet

        #expect(set?.lapCount == 2)
        #expect(set?.adjustedStartElapsed == 0.0)
        #expect(set?.adjustedEndElapsed == 55.0)
        #expect(set?.startResolution == .countdown)
        #expect(set?.endResolution == .sideButtonMatchedTap)
        #expect(set?.id == engine.completedSets.first?.id)
        #expect(engine.estimatedSet == nil)
    }

    @Test("A button press with no wall touch ends the set 1 second before the press")
    func buttonPressWithoutTouchEndsBeforePress() {
        var engine = SetTimingEngine(pool: pool)
        engine.handleRawEvent(lap(start: 1.5, end: 28.0))

        engine.endSet(pressedAt: 55.4, wallTouch: nil)
        let set = engine.handleRawEvent(lap(start: 28.0, end: 57.0))?.completedSet

        #expect(set?.adjustedEndElapsed == 54.4)
        #expect(set?.endResolution == .sideButtonFallback)
    }

    @Test("With no wall touch, a set ends at Apple's last lap when that lap ended before the press")
    func buttonPressWithoutTouchUsesEarlierAppleLap() {
        var engine = SetTimingEngine(pool: pool)
        engine.startSet(at: 0.0)
        engine.handleRawEvent(lap(start: 2.0, end: 26.0))
        engine.handleRawEvent(lap(start: 26.0, end: 50.0))

        let set = engine.endSet(pressedAt: 56.0, wallTouch: nil)?.completedSet

        #expect(set?.lapCount == 2)
        #expect(set?.adjustedEndElapsed == 50.0)
        #expect(set?.endResolution == .appleLastLap)
    }

    @Test("After 20 seconds without Apple's last lap, a set ended at a wall touch counts that lap")
    func estimateWithWallTouchBecomesSetAfterWait() {
        var engine = SetTimingEngine(pool: pool)
        engine.startSet(at: 0.0)
        engine.handleRawEvent(lap(start: 2.0, end: 27.0))
        engine.endSet(pressedAt: 56.5, wallTouch: touch(at: 55.0))

        #expect(engine.advanceClock(to: 74.9) == nil)
        let set = engine.advanceClock(to: 75.0)?.completedSet

        #expect(set?.lapCount == 2)
        #expect(set?.adjustedEndElapsed == 55.0)
        #expect(engine.estimatedSet == nil)
    }

    @Test("Pressing long after finishing, with no wall touch, ends the set at Apple's last lap")
    func latePressWithoutTouchEndsAtAppleLastLap() {
        var engine = SetTimingEngine(pool: pool)
        engine.startSet(at: 0.0)
        engine.handleRawEvent(lap(start: 2.0, end: 27.0))
        engine.handleRawEvent(lap(start: 27.0, end: 52.0))

        engine.endSet(pressedAt: 75.0, wallTouch: nil)
        #expect(engine.estimatedSet?.lapCount == 3)
        let set = engine.advanceClock(to: 94.0)?.completedSet

        #expect(set?.lapCount == 2)
        #expect(set?.adjustedEndElapsed == 52.0)
        #expect(set?.endResolution == .appleLastLap)
    }

    @Test("A set with no laps and no wall touch is dropped")
    func setWithoutLapsOrTouchIsDropped() {
        var engine = SetTimingEngine(pool: pool)
        engine.startSet(at: 0.0)
        engine.endSet(pressedAt: 5.0, wallTouch: nil)

        #expect(engine.advanceClock(to: 30.0) == nil)
        #expect(engine.completedSets.isEmpty)
        #expect(engine.estimatedSet == nil)
        #expect(engine.mode == .resting)
    }

    @Test("A lap that ends long after the set end starts the next set")
    func lapLongAfterSetEndStartsNextSet() {
        var engine = SetTimingEngine(pool: pool)
        engine.startSet(at: 0.0)
        engine.handleRawEvent(lap(start: 2.0, end: 27.0))
        engine.endSet(pressedAt: 56.5, wallTouch: touch(at: 55.0))

        let set = engine.handleRawEvent(lap(start: 70.0, end: 95.0))?.completedSet

        #expect(set?.lapCount == 2)
        #expect(engine.mode == .swimming)
        #expect(engine.totalLaps == 3)
    }

    @Test("The next set can start while the last set waits for Apple's last lap")
    func nextSetStartsWhileLastSetWaits() {
        var engine = SetTimingEngine(pool: pool)
        engine.startSet(at: 0.0)
        engine.handleRawEvent(lap(start: 2.0, end: 27.0))
        engine.endSet(pressedAt: 56.5, wallTouch: touch(at: 55.0))

        engine.startSet(at: 62.0)
        let firstSet = engine.handleRawEvent(lap(start: 27.0, end: 56.0))?.completedSet

        #expect(firstSet?.lapCount == 2)
        #expect(firstSet?.adjustedEndElapsed == 55.0)
        #expect(engine.mode == .swimming)

        engine.handleRawEvent(lap(start: 64.0, end: 89.0))
        engine.handleRawEvent(lap(start: 89.0, end: 115.0))
        let secondSet = engine.endSet(pressedAt: 117.0, wallTouch: touch(at: 115.2))?.completedSet

        #expect(secondSet?.lapCount == 2)
        #expect(secondSet?.adjustedStartElapsed == 62.0)
        #expect(secondSet?.adjustedEndElapsed == 115.2)
    }

    @Test("Starting a set while swimming is ignored")
    func startWhileSwimmingIsIgnored() {
        var engine = SetTimingEngine(pool: pool)
        engine.startSet(at: 0.0)
        engine.startSet(at: 20.0)
        engine.handleRawEvent(lap(start: 2.0, end: 27.0))

        let set = engine.endSet(pressedAt: 28.0, wallTouch: touch(at: 27.0))?.completedSet

        #expect(set?.adjustedStartElapsed == 0.0)
    }

    @Test("Apple's late set end for a set already ended with the buttons is ignored")
    func lateAppleSetEndIsIgnored() {
        var engine = SetTimingEngine(pool: pool)
        engine.startSet(at: 0.0)
        engine.handleRawEvent(lap(start: 2.0, end: 27.0))
        engine.endSet(pressedAt: 56.5, wallTouch: touch(at: 55.0))
        engine.handleRawEvent(lap(start: 27.0, end: 56.0))
        engine.startSet(at: 120.0)
        engine.handleRawEvent(lap(start: 122.0, end: 147.0))
        engine.endSet(pressedAt: 149.0, wallTouch: touch(at: 147.5))

        let lateAppleSetEnd = engine.handleRawEvent(segment(start: 2.0, end: 56.0, reportedAt: 150.0))

        #expect(lateAppleSetEnd == nil)
        #expect(engine.completedSets.count == 2)
    }

    @Test("Apple's late set end for the previous set doesn't finish the set waiting for its last lap")
    func previousSetEndDoesNotFinishWaitingSet() {
        var engine = SetTimingEngine(pool: pool)
        engine.startSet(at: 0.0)
        engine.handleRawEvent(lap(start: 2.0, end: 27.0))
        engine.endSet(pressedAt: 28.5, wallTouch: touch(at: 27.0))
        engine.startSet(at: 45.0)
        engine.handleRawEvent(lap(start: 47.0, end: 72.0))
        engine.endSet(pressedAt: 99.5, wallTouch: touch(at: 98.0))

        let previousSetEnd = engine.handleRawEvent(segment(start: 2.0, end: 27.4, reportedAt: 100.0))
        let set = engine.handleRawEvent(lap(start: 72.0, end: 98.3))?.completedSet

        #expect(previousSetEnd == nil)
        #expect(set?.lapCount == 2)
        #expect(set?.adjustedEndElapsed == 98.0)
    }

    @Test("Without button presses, Apple's laps start a set and Apple's set end closes it")
    func appleLapsAndSetEndWithoutPresses() {
        var engine = SetTimingEngine(pool: pool)
        engine.handleRawEvent(lap(start: 62.0, end: 89.0))
        #expect(engine.mode == .swimming)
        engine.handleRawEvent(lap(start: 89.0, end: 118.0))

        let set = engine.handleRawEvent(segment(start: 62.0, end: 118.0, reportedAt: 150.0))?.completedSet

        #expect(set?.lapCount == 2)
        #expect(set?.adjustedStartElapsed == 60.0)
        #expect(set?.adjustedEndElapsed == 118.0)
        #expect(set?.endResolution == .appleFallback)
        #expect(engine.mode == .resting)
    }

    @Test("Apple's late set end keeps the next set's laps in the next set")
    func appleSetEndKeepsNextSetLaps() {
        var engine = SetTimingEngine(pool: pool)
        engine.handleRawEvent(lap(start: 62.0, end: 89.0))
        engine.handleRawEvent(lap(start: 89.0, end: 118.0))
        engine.handleRawEvent(lap(start: 190.0, end: 215.0))

        let set = engine.handleRawEvent(segment(start: 62.0, end: 118.0, reportedAt: 220.0))?.completedSet

        #expect(set?.lapCount == 2)
        #expect(engine.mode == .swimming)
        #expect(engine.totalLaps == 3)
    }

    @Test("Apple's set start before a long wait at the wall uses the first lap's start")
    func appleSetStartLongBeforeFirstLapUsesFirstLap() {
        var engine = SetTimingEngine(pool: pool)
        engine.startSet(at: 32.8)
        engine.handleRawEvent(lap(start: 37.5, end: 58.1))
        engine.handleRawEvent(lap(start: 59.9, end: 83.0))

        let set = engine.handleRawEvent(segment(start: 1.8, end: 83.0, reportedAt: 200.0))?.completedSet

        #expect(set?.adjustedStartElapsed == 32.8)
        #expect(set?.startResolution == .countdown)
    }

    @Test("Handles zero-duration HealthKit lap markers")
    func handlesZeroDurationHealthKitLaps() {
        var engine = SetTimingEngine(pool: pool)
        engine.handleRawEvent(lap(start: 28.0, end: 28.0))
        engine.endSet(pressedAt: 56.0, wallTouch: touch(at: 55.0))

        let result = engine.handleRawEvent(lap(start: 56.0, end: 56.0))

        let set = result?.completedSet
        #expect(set?.appleStartElapsed == 28.0)
        #expect(set?.appleEndElapsed == 56.0)
        #expect(set?.adjustedStartElapsed == 30.0)
        #expect(set?.adjustedEndElapsed == 55.0)
        #expect(set?.lapCount == 2)
        #expect(result?.adjustedIntervals.map(\.kind) == [.lap, .lap, .segment])
        #expect(result?.adjustedIntervals[1].endElapsed == 55.0)
    }

    @Test("Tracks best 100 unit pace across multiple sets")
    func tracksBestPaceAcrossMultipleSets() {
        var engine = SetTimingEngine(pool: pool)

        engine.startSet(at: 0.0)
        engine.handleRawEvent(lap(start: 1.0, end: 30.0))
        engine.endSet(pressedAt: 56.0, wallTouch: touch(at: 55.0))
        engine.handleRawEvent(lap(start: 30.0, end: 56.0))
        #expect(engine.bestPacePer100 == 110.0)

        engine.startSet(at: 75.0)
        engine.handleRawEvent(lap(start: 76.0, end: 100.0))
        engine.endSet(pressedAt: 126.0, wallTouch: touch(at: 125.0))
        engine.handleRawEvent(lap(start: 100.0, end: 126.0))
        #expect(engine.bestPacePer100 == 100.0)
        #expect(engine.completedSets.count == 2)
    }

    @Test("Ending the workout finishes the set that is waiting for Apple's last lap")
    func endingWorkoutFinishesWaitingSet() {
        var engine = SetTimingEngine(pool: pool)
        engine.startSet(at: 0.0)
        engine.handleRawEvent(lap(start: 2.0, end: 27.0))
        engine.endSet(pressedAt: 56.5, wallTouch: touch(at: 55.0))

        let set = engine.finishOpenSet(at: 60.0)?.completedSet

        #expect(set?.lapCount == 2)
        #expect(engine.estimatedSet == nil)
    }

    @Test("Ending the workout mid-set finishes the set at the end of the workout")
    func endingWorkoutFinishesSetBeingSwum() {
        var engine = SetTimingEngine(pool: pool)
        engine.startSet(at: 0.0)
        engine.handleRawEvent(lap(start: 2.0, end: 27.0))

        let set = engine.finishOpenSet(at: 40.0)?.completedSet

        #expect(set?.lapCount == 1)
        #expect(set?.adjustedEndElapsed == 40.0)
        #expect(engine.mode == .resting)
    }

    private func lap(start: TimeInterval, end: TimeInterval) -> RawSwimEvent {
        RawSwimEvent(kind: .lap, startElapsed: start, endElapsed: end, recordedAtElapsed: end + 5.0, strokeStyle: .freestyle)
    }

    private func segment(start: TimeInterval, end: TimeInterval, reportedAt: TimeInterval) -> RawSwimEvent {
        RawSwimEvent(kind: .segment, startElapsed: start, endElapsed: end, recordedAtElapsed: reportedAt, strokeStyle: .freestyle)
    }

    private func touch(at elapsed: TimeInterval) -> WallTapCandidate {
        WallTapCandidate(elapsed: elapsed, peakAcceleration: 4.0, thresholdUsed: 2.5, accepted: true, source: .accelerometer)
    }
}
