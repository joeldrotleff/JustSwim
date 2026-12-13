import Foundation
import SwimCore
import Testing

@Suite("Action button countdown")
struct ActionButtonCountdownTests {
    private let pool = PoolConfiguration(length: 25, unit: .yards)

    @Test("Shows red at 3 and 2, yellow at 1, and green with GO")
    func showsTrafficLightForEachSecond() {
        let steps = [3, 2, 1, 0].map(SetStartCountdown.init(secondsLeft:))

        #expect(steps.map(\.litLight) == [.red, .red, .yellow, .green])
        #expect(steps.map(\.label) == ["3", "2", "1", "GO"])
    }

    @Test("Countdown GO is the exact set start, not snapped to the 15 second clock")
    func countdownGoIsExactSetStart() {
        var engine = SetTimingEngine(pool: pool)

        engine.recordCountdownGo(at: 40.0)
        let set = engine.handleRawEvent(appleSet(start: 44.0, end: 100.0))?.completedSet

        #expect(set?.adjustedStartElapsed == 40.0)
        #expect(set?.startResolution == .actionButtonCountdown)
    }

    @Test("Countdown GO puts the set in the swimming phase right away")
    func countdownGoStartsSwimming() {
        var engine = SetTimingEngine(pool: pool)

        engine.recordCountdownGo(at: 40.0)

        #expect(engine.phase == .swimming(lapsInCurrentSet: 0, setStartElapsed: 40.0))
    }

    @Test("Countdown started before Apple closes the previous set is kept for the next set")
    func countdownBeforePreviousSetClosesStartsNextSet() {
        var engine = SetTimingEngine(pool: pool)
        engine.recordCountdownGo(at: 0.0)

        engine.recordCountdownGo(at: 70.0)
        let previousSet = engine.handleRawEvent(appleSet(start: 2.0, end: 60.0))?.completedSet

        #expect(previousSet?.adjustedStartElapsed == 0.0)
        #expect(engine.phase == .swimming(lapsInCurrentSet: 0, setStartElapsed: 70.0))

        let nextSet = engine.handleRawEvent(appleSet(start: 73.0, end: 130.0))?.completedSet

        #expect(nextSet?.adjustedStartElapsed == 70.0)
        #expect(nextSet?.startResolution == .actionButtonCountdown)
    }

    @Test("Countdown long before Apple's set start is ignored")
    func staleCountdownIsIgnored() {
        var engine = SetTimingEngine(pool: pool)

        engine.recordCountdownGo(at: 10.0)
        let set = engine.handleRawEvent(appleSet(start: 104.0, end: 160.0))?.completedSet

        #expect(set?.adjustedStartElapsed == 105.0)
        #expect(set?.startResolution == .appleSnapped15s)
    }

    private func appleSet(start: TimeInterval, end: TimeInterval) -> RawSwimEvent {
        RawSwimEvent(kind: .segment, startElapsed: start, endElapsed: end, recordedAtElapsed: end, strokeStyle: .freestyle)
    }
}
