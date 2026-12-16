import Foundation

public struct SetFinishDetector: Sendable {
    public struct Output: Equatable, Sendable {
        public var spike: WallTapCandidate?
        public var finish: SetFinishDetection?
    }

    public var spikeThreshold: Double
    public var spikeCooldownSeconds: TimeInterval
    public var stillnessWindowSeconds: TimeInterval
    public var stillnessMotionLimit: Double
    public var spikeLookbackSeconds: TimeInterval

    private var windowSamples: [AccelerometerSample] = []
    private var recentSpikes: [WallTapCandidate] = []
    private var lastSpikeElapsed: TimeInterval?
    private var isStill = false

    public init(
        spikeThreshold: Double = 2.5,
        spikeCooldownSeconds: TimeInterval = 1.0,
        stillnessWindowSeconds: TimeInterval = 4.0,
        stillnessMotionLimit: Double = 0.13,
        spikeLookbackSeconds: TimeInterval = 3.0
    ) {
        self.spikeThreshold = spikeThreshold
        self.spikeCooldownSeconds = spikeCooldownSeconds
        self.stillnessWindowSeconds = stillnessWindowSeconds
        self.stillnessMotionLimit = stillnessMotionLimit
        self.spikeLookbackSeconds = spikeLookbackSeconds
    }

    public mutating func process(
        _ sample: AccelerometerSample,
        source: WallTapSource = .accelerometer
    ) -> Output {
        var output = Output()
        output.spike = recordSpikeIfNeeded(sample, source: source)

        windowSamples.append(sample)
        let windowStart = sample.elapsed - stillnessWindowSeconds
        windowSamples.removeAll { $0.elapsed < windowStart }
        recentSpikes.removeAll { $0.elapsed < windowStart - spikeLookbackSeconds }

        guard let firstInWindow = windowSamples.first,
              sample.elapsed - firstInWindow.elapsed >= stillnessWindowSeconds * 0.95
        else {
            return output
        }

        let motion = Self.motion(of: windowSamples)
        guard motion < stillnessMotionLimit else {
            isStill = false
            return output
        }
        guard !isStill else { return output }
        isStill = true

        let stillnessStart = firstInWindow.elapsed
        let strongestSpike = recentSpikes
            .filter { $0.elapsed >= stillnessStart - spikeLookbackSeconds && $0.elapsed <= stillnessStart }
            .max { $0.peakAcceleration < $1.peakAcceleration }
        guard let strongestSpike else { return output }

        output.finish = SetFinishDetection(
            spikeElapsed: strongestSpike.elapsed,
            peakAcceleration: strongestSpike.peakAcceleration,
            stillnessStartElapsed: stillnessStart,
            detectedAtElapsed: sample.elapsed,
            stillnessMotion: motion,
            spikeThreshold: spikeThreshold,
            stillnessMotionLimit: stillnessMotionLimit
        )
        return output
    }

    private mutating func recordSpikeIfNeeded(
        _ sample: AccelerometerSample,
        source: WallTapSource
    ) -> WallTapCandidate? {
        let magnitude = sample.magnitude
        guard magnitude >= spikeThreshold else { return nil }
        if let lastSpikeElapsed, sample.elapsed - lastSpikeElapsed < spikeCooldownSeconds {
            return nil
        }
        lastSpikeElapsed = sample.elapsed
        let spike = WallTapCandidate(
            elapsed: sample.elapsed,
            peakAcceleration: magnitude,
            thresholdUsed: spikeThreshold,
            accepted: true,
            source: source
        )
        recentSpikes.append(spike)
        return spike
    }

    private static func motion(of samples: [AccelerometerSample]) -> Double {
        let magnitudes = samples.map(\.magnitude)
        let mean = magnitudes.reduce(0, +) / Double(magnitudes.count)
        let variance = magnitudes.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(magnitudes.count)
        return variance.squareRoot()
    }

    public static func syntheticWallFinishSamples(
        at elapsed: TimeInterval,
        peakAcceleration: Double = 4.5,
        stillSeconds: TimeInterval = 4.5
    ) -> [AccelerometerSample] {
        let impact = [
            AccelerometerSample(elapsed: max(0, elapsed - 0.04), x: 0.1, y: 0.9, z: 0.2),
            AccelerometerSample(elapsed: max(0, elapsed - 0.02), x: 0.5, y: 1.4, z: 0.3),
            AccelerometerSample(elapsed: elapsed, x: peakAcceleration, y: 0.2, z: 0.1),
        ]
        let stillCount = Int(stillSeconds * 50)
        let still = (1 ... stillCount).map { index in
            AccelerometerSample(elapsed: elapsed + Double(index) * 0.02, x: 0.1, y: 0.98, z: 0.15)
        }
        return impact + still
    }
}
