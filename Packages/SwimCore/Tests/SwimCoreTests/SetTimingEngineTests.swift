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

    @Test("Countdown shows red, yellow and green in the 3 seconds before a 15 second mark, then Go")
    func evaluatesTrafficLightCountdownSequence() {
        #expect(IntervalCountdownState.evaluate(elapsed: 0.0).isVisible == false)
        #expect(IntervalCountdownState.evaluate(elapsed: 26.9).isVisible == false)

        let at27 = IntervalCountdownState.evaluate(elapsed: 27.0)
        #expect(at27.litLight == .red)
        #expect(at27.showsGoText == false)

        let at28 = IntervalCountdownState.evaluate(elapsed: 28.0)
        #expect(at28.litLight == .yellow)
        #expect(at28.showsGoText == false)

        let at29 = IntervalCountdownState.evaluate(elapsed: 29.0)
        #expect(at29.litLight == .green)
        #expect(at29.showsGoText == false)

        let at30 = IntervalCountdownState.evaluate(elapsed: 30.0)
        #expect(at30.litLight == .green)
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

    @Test("Calculates equivalent 100 yard pace for 2 x 25y in 55s")
    func calculatesEquivalent100YardPace() {
        let pace = SwimFormatting.equivalentPacePer100(distance: 50, duration: 55.0)
        #expect(pace == 110.0)
        #expect(SwimFormatting.formatPaceWithUnit(pace, unit: .yards) == "1:50/100y")
        #expect(SwimFormatting.formatPaceWithUnit(pace, unit: .meters) == "1:50/100m")
    }

    @Test("A button press ends the set at the wall touch and shows an estimate until Apple's last lap")
    func buttonPressShowsEstimateThenFinalSet() {
        var engine = SetTimingEngine(pool: pool)
        engine.recordCountdownGo(at: 0.0)
        engine.handleRawEvent(lap(start: 2.0, end: 27.0))

        engine.recordSetEndPress(at: 56.5, wallTouch: touch(at: 55.0))

        guard case let .waitingForLastLap(estimate) = engine.phase else {
            Issue.record("Expected an estimate while waiting for the last lap")
            return
        }
        #expect(estimate.lapCount == 2)
        #expect(estimate.adjustedEndElapsed == 55.0)
        #expect(estimate.pacePer100 == 110.0)

        let set = engine.handleRawEvent(lap(start: 27.0, end: 56.0))?.completedSet

        #expect(set?.lapCount == 2)
        #expect(set?.adjustedStartElapsed == 0.0)
        #expect(set?.adjustedEndElapsed == 55.0)
        #expect(set?.explicitEndSignalElapsed == 56.5)
        #expect(set?.wallTapElapsed == 55.0)
        #expect(set?.startResolution == .actionButtonCountdown)
        #expect(set?.endResolution == .sideButtonMatchedTap)
        #expect(set?.correction == 1.0)
        #expect(engine.phase == .resting(lastSet: set!))
    }

    @Test("A button press with no wall touch ends the set 1 second before the press")
    func buttonPressWithoutTouchEndsOneSecondBeforePress() {
        var engine = SetTimingEngine(pool: pool)
        engine.handleRawEvent(lap(start: 1.5, end: 28.0))

        engine.recordSetEndPress(at: 55.4, wallTouch: nil)
        let set = engine.handleRawEvent(lap(start: 28.0, end: 57.0))?.completedSet

        #expect(set?.adjustedEndElapsed == 54.4)
        #expect(set?.endResolution == .sideButtonFallback)
        #expect(set?.usedFallbackEndTime == true)
    }

    @Test("After 20 seconds without Apple's last lap, the estimate becomes the set")
    func estimateBecomesSetAfter20Seconds() {
        var engine = SetTimingEngine(pool: pool)
        engine.recordCountdownGo(at: 0.0)
        engine.handleRawEvent(lap(start: 2.0, end: 27.0))
        engine.recordSetEndPress(at: 56.5, wallTouch: touch(at: 55.0))

        #expect(engine.advanceClock(to: 74.9) == nil)
        let set = engine.advanceClock(to: 75.0)?.completedSet

        #expect(set?.lapCount == 2)
        #expect(set?.adjustedEndElapsed == 55.0)
    }

    @Test("A lap that ends long after the set end starts the next set")
    func lapLongAfterSetEndStartsNextSet() {
        var engine = SetTimingEngine(pool: pool)
        engine.recordCountdownGo(at: 0.0)
        engine.handleRawEvent(lap(start: 2.0, end: 27.0))
        engine.recordSetEndPress(at: 56.5, wallTouch: touch(at: 55.0))

        let set = engine.handleRawEvent(lap(start: 70.0, end: 95.0))?.completedSet

        #expect(set?.lapCount == 2)
        #expect(engine.phase == .swimming(lapsInCurrentSet: 1, setStartElapsed: 70.0))
    }

    @Test("Apple's late set end for a set already ended with the buttons is ignored")
    func lateAppleSetEndForFinishedSetIsIgnored() {
        var engine = SetTimingEngine(pool: pool)
        engine.recordCountdownGo(at: 0.0)
        engine.handleRawEvent(lap(start: 2.0, end: 27.0))
        engine.recordSetEndPress(at: 56.5, wallTouch: touch(at: 55.0))
        engine.handleRawEvent(lap(start: 27.0, end: 56.0))

        let lateAppleSetEnd = engine.handleRawEvent(segment(start: 2.0, end: 56.0, reportedAt: 140.0))

        #expect(lateAppleSetEnd == nil)
        #expect(engine.completedSets.count == 1)
    }

    @Test("Without a button press, Apple's set end closes the set and the next set's lap is kept")
    func appleSetEndClosesSetAndKeepsNextSetsLap() {
        var engine = SetTimingEngine(pool: pool)
        engine.handleRawEvent(lap(start: 62.0, end: 89.0))
        engine.handleRawEvent(lap(start: 89.0, end: 118.0))
        engine.handleRawEvent(lap(start: 190.0, end: 215.0))

        let set = engine.handleRawEvent(segment(start: 62.0, end: 118.0, reportedAt: 220.0))?.completedSet

        #expect(set?.lapCount == 2)
        #expect(set?.adjustedStartElapsed == 60.0)
        #expect(set?.adjustedEndElapsed == 118.0)
        #expect(set?.endResolution == .appleFallback)
        #expect(set?.usedFallbackEndTime == true)
        #expect(engine.phase == .swimming(lapsInCurrentSet: 1, setStartElapsed: 190.0))
    }

    @Test("A button press just after Apple ended the set moves the set end to the wall touch")
    func buttonPressJustAfterAppleSetEndCorrectsEnd() {
        var engine = SetTimingEngine(pool: pool)
        engine.handleRawEvent(lap(start: 60.0, end: 88.0))
        let closed = engine.handleRawEvent(segment(start: 60.0, end: 88.0, reportedAt: 88.0))
        #expect(closed?.completedSet.endResolution == .appleFallback)

        let corrected = engine.recordSetEndPress(at: 92.0, wallTouch: touch(at: 91.0))

        #expect(corrected?.completedSet.adjustedEndElapsed == 91.0)
        #expect(corrected?.completedSet.endResolution == .sideButtonMatchedTap)
        #expect(corrected?.adjustedIntervals.last?.endElapsed == 91.0)
        #expect(engine.lastCompletedSet?.adjustedEndElapsed == 91.0)
    }

    @Test("A button press more than 6 seconds after Apple's set end is ignored")
    func buttonPressLongAfterAppleSetEndIsIgnored() {
        var engine = SetTimingEngine(pool: pool)
        engine.handleRawEvent(segment(start: 60.0, end: 88.0, reportedAt: 88.0))

        let corrected = engine.recordSetEndPress(at: 94.5, wallTouch: touch(at: 93.0))

        #expect(corrected == nil)
        #expect(engine.lastCompletedSet?.adjustedEndElapsed == 88.0)
    }

    @Test("Handles zero-duration HealthKit lap markers")
    func handlesZeroDurationHealthKitLaps() {
        var engine = SetTimingEngine(pool: pool)
        engine.handleRawEvent(lap(start: 28.0, end: 28.0))
        engine.recordSetEndPress(at: 56.0, wallTouch: touch(at: 55.0))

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

        engine.recordCountdownGo(at: 0.0)
        engine.handleRawEvent(lap(start: 1.0, end: 30.0))
        engine.recordSetEndPress(at: 56.0, wallTouch: touch(at: 55.0))
        engine.handleRawEvent(lap(start: 30.0, end: 56.0))
        #expect(engine.bestPacePer100 == 110.0)

        engine.recordCountdownGo(at: 75.0)
        engine.handleRawEvent(lap(start: 76.0, end: 100.0))
        engine.recordSetEndPress(at: 126.0, wallTouch: touch(at: 125.0))
        engine.handleRawEvent(lap(start: 100.0, end: 126.0))
        #expect(engine.bestPacePer100 == 100.0)
        #expect(engine.completedSets.count == 2)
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
