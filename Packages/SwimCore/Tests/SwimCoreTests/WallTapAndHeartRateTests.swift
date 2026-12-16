import Foundation
@testable import SwimCore
import Testing

@Suite("Wall Tap Detector and Heart Rate Zones")
struct WallTapAndHeartRateTests {
    @Test("Accepts spike above threshold and rejects second spike inside cooldown")
    func acceptsSpikeAndEnforcesCooldown() {
        var detector = WallTapDetector(accelerationThreshold: 3.2, cooldownSeconds: 1.5)

        let baseline = detector.process(AccelerometerSample(elapsed: 10.0, x: 0.1, y: 0.9, z: 0.1))
        #expect(baseline == nil)

        let nearMiss = detector.process(AccelerometerSample(elapsed: 11.0, x: 2.5, y: 0.2, z: 0.1))
        #expect(nearMiss != nil)
        #expect(nearMiss?.accepted == false)

        let acceptedTap = detector.process(AccelerometerSample(elapsed: 12.0, x: 4.0, y: 0.1, z: 0.1))
        #expect(acceptedTap?.accepted == true)

        let inCooldown = detector.process(AccelerometerSample(elapsed: 12.5, x: 4.5, y: 0.1, z: 0.1))
        #expect(inCooldown?.accepted == false)

        let afterCooldown = detector.process(AccelerometerSample(elapsed: 13.6, x: 4.2, y: 0.1, z: 0.1))
        #expect(afterCooldown?.accepted == true)
    }

    @Test("Synthetic wall tap samples trigger detector cleanly")
    func syntheticTapSamplesTriggerDetector() {
        var detector = WallTapDetector(accelerationThreshold: 3.2, cooldownSeconds: 1.5)
        let samples = WallTapDetector.syntheticTapSamples(at: 42.0, peakAcceleration: 4.5)
        let accepted = samples.compactMap { detector.process($0, source: .simulated) }.filter(\.accepted)

        #expect(accepted.count == 1)
        #expect(accepted.first?.elapsed == 42.0)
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
}
