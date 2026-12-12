import Foundation

public struct HeartRateZoneTracker: Sendable {
    public let restingHeartRate: Int
    public let maxHeartRate: Int
    public private(set) var zones: [HeartRateZoneSummary]
    public private(set) var currentHeartRate: Double?
    public private(set) var currentZone: Int?

    private var heartRateSampleSum: Double = 0
    private var heartRateSampleCount: Int = 0

    public init(restingHeartRate: Int = 60, maxHeartRate: Int = 190) {
        let clampedResting = max(35, min(restingHeartRate, 110))
        let clampedMax = max(clampedResting + 30, min(maxHeartRate, 225))
        self.restingHeartRate = clampedResting
        self.maxHeartRate = clampedMax
        zones = Self.buildZones(resting: clampedResting, maxHR: clampedMax)
    }

    public init(zones: [HeartRateZoneSummary], restingHeartRate: Int = 60, maxHeartRate: Int = 190) {
        self.init(restingHeartRate: restingHeartRate, maxHeartRate: maxHeartRate)
        if zones.count == 5 {
            self.zones = zones
        }
    }

    public var averageHeartRate: Double? {
        guard heartRateSampleCount > 0 else { return nil }
        return heartRateSampleSum / Double(heartRateSampleCount)
    }

    public mutating func recordHeartRate(_ bpm: Double, duration: TimeInterval) {
        guard bpm > 0 else { return }
        currentHeartRate = bpm
        heartRateSampleSum += bpm
        heartRateSampleCount += 1

        let zoneIndex = zoneIndexFor(bpm: bpm)
        currentZone = zones[zoneIndex].zone
        if duration > 0 {
            zones[zoneIndex].secondsInZone += duration
        }
    }

    public func zoneFor(bpm: Double) -> Int {
        zones[zoneIndexFor(bpm: bpm)].zone
    }

    private func zoneIndexFor(bpm: Double) -> Int {
        let rounded = Int(bpm.rounded())
        for (index, zone) in zones.enumerated() {
            if rounded <= zone.upperBoundBPM || index == zones.count - 1 {
                return index
            }
        }
        return zones.count - 1
    }

    private static func buildZones(resting: Int, maxHR: Int) -> [HeartRateZoneSummary] {
        let reserve = Double(maxHR - resting)
        let boundary60 = resting + Int((reserve * 0.60).rounded())
        let boundary70 = resting + Int((reserve * 0.70).rounded())
        let boundary80 = resting + Int((reserve * 0.80).rounded())
        let boundary90 = resting + Int((reserve * 0.90).rounded())

        return [
            HeartRateZoneSummary(zone: 1, lowerBoundBPM: 0, upperBoundBPM: boundary60),
            HeartRateZoneSummary(zone: 2, lowerBoundBPM: boundary60 + 1, upperBoundBPM: boundary70),
            HeartRateZoneSummary(zone: 3, lowerBoundBPM: boundary70 + 1, upperBoundBPM: boundary80),
            HeartRateZoneSummary(zone: 4, lowerBoundBPM: boundary80 + 1, upperBoundBPM: boundary90),
            HeartRateZoneSummary(zone: 5, lowerBoundBPM: boundary90 + 1, upperBoundBPM: maxHR),
        ]
    }
}
