import Foundation

public enum SwimFormatting {
    public static func formatElapsedTime(_ seconds: TimeInterval) -> String {
        let clamped = max(0, Int(seconds.rounded(.down)))
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let secs = clamped % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }

    public static func formatElapsedTime(_ seconds: TimeInterval, showsHundredths: Bool) -> String {
        guard showsHundredths else { return formatElapsedTime(seconds) }
        let hundredths = Int((max(0, seconds) * 100).rounded(.down)) % 100
        return formatElapsedTime(seconds) + String(format: ".%02d", hundredths)
    }

    public static func formatSetDuration(_ seconds: TimeInterval) -> String {
        let clamped = max(0, Int(seconds.rounded()))
        let minutes = clamped / 60
        let secs = clamped % 60
        if minutes > 0 {
            return String(format: "%d:%02d", minutes, secs)
        }
        return "\(secs)s"
    }

    public static func formatPreciseDuration(_ seconds: TimeInterval) -> String {
        let clamped = max(0, seconds)
        let minutes = Int(clamped) / 60
        let remainder = clamped - Double(minutes * 60)
        if minutes > 0 {
            return String(format: "%d:%04.1f", minutes, remainder)
        }
        return String(format: "%.1fs", remainder)
    }

    public static func formatSignedDelta(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite else { return "0.0s" }
        if abs(seconds) < 0.05 {
            return "0.0s"
        }
        let sign = seconds > 0 ? "+" : "-"
        return String(format: "%@%.1fs", sign, abs(seconds))
    }

    public static func equivalentPacePer100(distance: Int, duration: TimeInterval) -> TimeInterval? {
        guard distance > 0, duration > 0 else { return nil }
        return duration / (Double(distance) / 100.0)
    }

    public static func formatPace(_ secondsPer100: TimeInterval?) -> String {
        guard let secondsPer100, secondsPer100.isFinite, secondsPer100 > 0 else {
            return "--:--"
        }
        let rounded = Int(secondsPer100.rounded())
        let minutes = rounded / 60
        let secs = rounded % 60
        return String(format: "%d:%02d", minutes, secs)
    }

    public static func formatPaceWithUnit(_ secondsPer100: TimeInterval?, unit: PoolUnit) -> String {
        guard let secondsPer100, secondsPer100.isFinite, secondsPer100 > 0 else {
            return "--:--/\(unit.paceUnitLabel)"
        }
        return "\(formatPace(secondsPer100))/\(unit.paceUnitLabel)"
    }

    public static func formatDistance(_ distance: Int, unit: PoolUnit) -> String {
        "\(distance) \(unit.shortLabel)"
    }
}
