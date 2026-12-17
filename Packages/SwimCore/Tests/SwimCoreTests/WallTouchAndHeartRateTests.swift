import Foundation
@testable import SwimCore
import Testing

@Suite("Wall Touch Finder and Heart Rate Zones")
struct WallTouchAndHeartRateTests {
    private let finder = WallTouchFinder()

    @Test("Finds the strongest reading in the 3 seconds before the button press")
    func findsStrongestTouchBeforePress() {
        let samples = swimming(from: 50, to: 55)
            + [AccelerometerSample(elapsed: 55.0, x: 3.0, y: 0.2, z: 0.1)]
            + [AccelerometerSample(elapsed: 55.6, x: 4.4, y: 0.2, z: 0.1)]
            + still(from: 55.62, to: 57)

        let touch = finder.strongestTouch(before: 57.0, in: samples)

        #expect(touch?.elapsed == 55.6)
    }

    @Test("Ignores a touch more than 3 seconds before the button press")
    func ignoresTouchLongBeforePress() {
        let samples = [AccelerometerSample(elapsed: 53.5, x: 4.4, y: 0.2, z: 0.1)] + still(from: 53.52, to: 57)

        #expect(finder.strongestTouch(before: 57.0, in: samples) == nil)
    }

    @Test("Ignores readings below 2.5 g")
    func ignoresWeakReadings() {
        let samples = swimming(from: 54, to: 57)

        #expect(finder.strongestTouch(before: 57.0, in: samples) == nil)
    }

    @Test("Tracks heart rate zones and accumulates time in zone")
    func tracksHeartRateZonesAndAccumulatesTime() {
        var tracker = HeartRateZoneTracker(restingHeartRate: 60, maxHeartRate: 190)

        tracker.recordHeartRate(125, duration: 10)
        #expect(tracker.currentZone == 1)

        tracker.recordHeartRate(150, duration: 20)
        #expect(tracker.currentZone == 2)

        tracker.recordHeartRate(172, duration: 30)
        #expect(tracker.currentZone == 4)

        #expect(tracker.zones[0].secondsInZone == 10)
        #expect(tracker.zones[1].secondsInZone == 20)
        #expect(tracker.zones[3].secondsInZone == 30)
        #expect(tracker.averageHeartRate != nil)
    }

    @Test("Formats elapsed workout times for minutes and hours")
    func formatsElapsedWorkoutTimes() {
        #expect(SwimFormatting.formatElapsedTime(0) == "00:00")
        #expect(SwimFormatting.formatElapsedTime(1402) == "23:22")
        #expect(SwimFormatting.formatElapsedTime(3665) == "1:01:05")
        #expect(SwimFormatting.formatElapsedTime(83.456, showsHundredths: true) == "01:23.45")
        #expect(SwimFormatting.formatElapsedTime(83.456, showsHundredths: false) == "01:23")
    }

    private func swimming(from start: TimeInterval, to end: TimeInterval) -> [AccelerometerSample] {
        stride(from: start, to: end, by: 0.02).map { elapsed in
            AccelerometerSample(elapsed: elapsed, x: 1.5 * sin(2 * .pi * elapsed), y: 1.0, z: 0.2)
        }
    }

    private func still(from start: TimeInterval, to end: TimeInterval) -> [AccelerometerSample] {
        stride(from: start, to: end, by: 0.02).map { elapsed in
            AccelerometerSample(elapsed: elapsed, x: 0.1, y: 0.98, z: 0.15)
        }
    }
}
