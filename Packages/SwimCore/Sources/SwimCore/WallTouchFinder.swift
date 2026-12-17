import Foundation

public struct WallTouchFinder: Sendable {
    public var lookbackSeconds: TimeInterval
    public var minimumAcceleration: Double

    public init(lookbackSeconds: TimeInterval = 3.0, minimumAcceleration: Double = 2.5) {
        self.lookbackSeconds = lookbackSeconds
        self.minimumAcceleration = minimumAcceleration
    }

    public func strongestTouch(
        before pressElapsed: TimeInterval,
        in samples: [AccelerometerSample]
    ) -> WallTapCandidate? {
        let strongest = samples
            .filter { $0.elapsed >= pressElapsed - lookbackSeconds && $0.elapsed <= pressElapsed }
            .max { $0.magnitude < $1.magnitude }
        guard let strongest, strongest.magnitude >= minimumAcceleration else { return nil }
        return WallTapCandidate(
            elapsed: strongest.elapsed,
            peakAcceleration: strongest.magnitude,
            thresholdUsed: minimumAcceleration,
            accepted: true,
            source: .accelerometer
        )
    }

    public static func syntheticTouchSamples(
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
