import Foundation

public struct WallTapDetector: Sendable {
    public var accelerationThreshold: Double
    public var cooldownSeconds: TimeInterval
    public var nearMissRatio: Double
    public private(set) var lastAcceptedTapElapsed: TimeInterval?

    public init(
        accelerationThreshold: Double = 3.2,
        cooldownSeconds: TimeInterval = 1.5,
        nearMissRatio: Double = 0.7
    ) {
        self.accelerationThreshold = accelerationThreshold
        self.cooldownSeconds = cooldownSeconds
        self.nearMissRatio = nearMissRatio
    }

    public mutating func reset() {
        lastAcceptedTapElapsed = nil
    }

    public mutating func process(
        _ sample: AccelerometerSample,
        source: WallTapSource = .accelerometer
    ) -> WallTapCandidate? {
        let magnitude = sample.magnitude
        let nearMissFloor = accelerationThreshold * nearMissRatio
        guard magnitude >= nearMissFloor else {
            return nil
        }

        let meetsThreshold = magnitude >= accelerationThreshold
        let outsideCooldown: Bool
        if let lastAcceptedTapElapsed {
            outsideCooldown = (sample.elapsed - lastAcceptedTapElapsed) >= cooldownSeconds
        } else {
            outsideCooldown = true
        }

        let accepted = meetsThreshold && outsideCooldown
        if accepted {
            lastAcceptedTapElapsed = sample.elapsed
        }

        return WallTapCandidate(
            elapsed: sample.elapsed,
            peakAcceleration: magnitude,
            thresholdUsed: accelerationThreshold,
            accepted: accepted,
            source: source
        )
    }

    public static func syntheticTapSamples(
        at elapsed: TimeInterval,
        peakAcceleration: Double = 4.5
    ) -> [AccelerometerSample] {
        [
            AccelerometerSample(elapsed: max(0, elapsed - 0.04), x: 0.1, y: 0.9, z: 0.2),
            AccelerometerSample(elapsed: max(0, elapsed - 0.02), x: 0.5, y: 1.4, z: 0.3),
            AccelerometerSample(elapsed: elapsed, x: peakAcceleration, y: 0.2, z: 0.1),
            AccelerometerSample(elapsed: elapsed + 0.02, x: 1.2, y: 0.7, z: 0.2),
            AccelerometerSample(elapsed: elapsed + 0.04, x: 0.1, y: 1.0, z: 0.1),
        ]
    }
}
