import Foundation
import SwimCore
import Testing

@Suite("Set start countdown")
struct SetStartCountdownTests {
    private let pool = PoolConfiguration(length: 25, unit: .yards)

    @Test("Shows red at 3, yellow at 2, green at 1, then GO")
    func showsTrafficLightForEachSecond() {
        let steps = [3, 2, 1, 0].map(SetStartCountdown.init(secondsLeft:))

        #expect(steps.map(\.litLight) == [.red, .yellow, .green, .green])
        #expect(steps.map(\.label) == ["3", "2", "1", "GO"])
    }

    @Test("Countdown GO is the exact set start, not snapped to the 15 second clock")
    func countdownGoIsExactSetStart() {
        var engine = SetTimingEngine(pool: pool)

        engine.startSet(at: 40.0)
        engine.handleRawEvent(lap(start: 44.0, end: 70.0))
        engine.handleRawEvent(lap(start: 70.0, end: 100.0))
        let set = engine.endSet(pressedAt: 101.0, wallTouch: nil)?.completedSet

        #expect(set?.adjustedStartElapsed == 40.0)
        #expect(set?.startResolution == .countdown)
    }

    @Test("Countdown GO puts the workout in swimming mode right away")
    func countdownGoStartsSwimming() {
        var engine = SetTimingEngine(pool: pool)

        engine.startSet(at: 40.0)

        #expect(engine.mode == .swimming)
    }

    @Test("Countdown long before Apple's set start is ignored")
    func staleCountdownIsIgnored() {
        var engine = SetTimingEngine(pool: pool)

        engine.startSet(at: 10.0)
        engine.handleRawEvent(lap(start: 104.0, end: 130.0))
        let set = engine.endSet(pressedAt: 131.0, wallTouch: nil)?.completedSet

        #expect(set?.adjustedStartElapsed == 105.0)
        #expect(set?.startResolution == .appleSnapped15s)
    }

    private func lap(start: TimeInterval, end: TimeInterval) -> RawSwimEvent {
        RawSwimEvent(kind: .lap, startElapsed: start, endElapsed: end, recordedAtElapsed: end + 5.0, strokeStyle: .freestyle)
    }
}
