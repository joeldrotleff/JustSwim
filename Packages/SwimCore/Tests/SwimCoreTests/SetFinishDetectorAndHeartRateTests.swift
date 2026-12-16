import Foundation
@testable import SwimCore
import Testing

@Suite("Set Finish Detector and Heart Rate Zones")
struct SetFinishDetectorAndHeartRateTests {
    @Test("A wall touch followed by stillness is a set finish")
    func wallTouchThenStillnessIsAFinish() {
        var detector = SetFinishDetector()
        let samples = swimming(from: 0, to: 10) + SetFinishDetector.syntheticWallFinishSamples(at: 10.0)

        let finishes = samples.compactMap { detector.process($0).finish }

        #expect(finishes.count == 1)
        #expect(finishes.first?.spikeElapsed == 10.0)
    }

    @Test("A turn followed by more swimming is not a set finish")
    func turnThenSwimmingIsNotAFinish() {
        var detector = SetFinishDetector()
        let samples = swimming(from: 0, to: 10)
            + [AccelerometerSample(elapsed: 10.0, x: 4.5, y: 0.2, z: 0.1)]
            + swimming(from: 10.02, to: 20)

        let outputs = samples.map { detector.process($0) }

        #expect(outputs.compactMap(\.finish).isEmpty)
        #expect(outputs.compactMap(\.spike).map(\.elapsed) == [10.0])
    }

    @Test("Stillness without a wall touch is not a set finish")
    func stillnessWithoutTouchIsNotAFinish() {
        var detector = SetFinishDetector()
        let samples = swimming(from: 0, to: 10) + still(from: 10.02, to: 20)

        #expect(samples.compactMap { detector.process($0).finish }.isEmpty)
    }

    @Test("Reports one spike per second")
    func reportsOneSpikePerSecond() {
        var detector = SetFinishDetector()
        let samples = [
            AccelerometerSample(elapsed: 5.0, x: 3.0, y: 0.2, z: 0.1),
            AccelerometerSample(elapsed: 5.5, x: 4.0, y: 0.2, z: 0.1),
            AccelerometerSample(elapsed: 6.1, x: 3.5, y: 0.2, z: 0.1),
        ]

        let spikes = samples.compactMap { detector.process($0).spike }

        #expect(spikes.map(\.elapsed) == [5.0, 6.1])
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
