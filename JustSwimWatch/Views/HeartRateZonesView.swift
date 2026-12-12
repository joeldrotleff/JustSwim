import SwiftUI
import SwimCore

struct HeartRateZonesView: View {
    @Environment(WatchWorkoutStore.self) private var store
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Circle()
                    .fill(SwimPalette.workoutBadgeFill)
                    .frame(width: 34, height: 34)
                    .overlay {
                        Image(systemName: "figure.pool.swim")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(SwimPalette.workoutGreen)
                    }

                Spacer()
            }

            Spacer(minLength: 4)

            zoneMeterBar
                .padding(.bottom, 6)

            VStack(alignment: .leading, spacing: -3) {
                HStack(alignment: .center, spacing: 5) {
                    Text(formattedCurrentHeartRate)
                        .font(.system(size: 36, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    Image(systemName: store.heartRateTracker.currentHeartRate == nil ? "heart" : "heart.fill")
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(SwimPalette.heartRed)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)

                HStack(alignment: .center, spacing: 7) {
                    Text(SwimFormatting.formatElapsedTime(currentZoneDuration))
                        .font(.system(size: 36, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(activeZoneColor)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("ZONE \(activeZoneNumber)")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(activeZoneColor)
                        Text(activeZoneRangeLabel)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(formattedAverageHeartRate)
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    Text("AVG")
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                    Image(systemName: "heart.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(SwimPalette.heartRed)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.black)
        .opacity(isLuminanceReduced ? 0.65 : 1.0)
    }

    private var zoneMeterBar: some View {
        HStack(alignment: .center, spacing: 4) {
            ForEach(store.heartRateTracker.zones) { zone in
                let isActive = store.heartRateTracker.currentZone == zone.zone
                let color = SwimPalette.zoneColor(zone.zone)

                GeometryReader { proxy in
                    RoundedRectangle(cornerRadius: isActive ? 6 : 4, style: .continuous)
                        .fill(color.opacity(isActive ? 1.0 : 0.30))
                        .overlay(alignment: .leading) {
                            if isActive {
                                let fraction = progressWithinZone(zone)
                                let clampedX = max(3, min(proxy.size.width - 7, proxy.size.width * fraction - 2))
                                Capsule()
                                    .fill(.white)
                                    .frame(width: 4, height: max(6, proxy.size.height - 6))
                                    .offset(x: clampedX)
                            }
                        }
                }
                .frame(height: isActive ? 24 : 14)
            }
        }
        .frame(height: 24)
        .animation(.smooth(duration: 0.25), value: store.heartRateTracker.currentZone)
    }

    private var activeZoneNumber: Int {
        store.heartRateTracker.currentZone ?? 1
    }

    private var activeZoneSummary: HeartRateZoneSummary? {
        store.heartRateTracker.zones.first { $0.zone == activeZoneNumber }
    }

    private var activeZoneColor: Color {
        SwimPalette.zoneColor(activeZoneNumber)
    }

    private var currentZoneDuration: TimeInterval {
        activeZoneSummary?.secondsInZone ?? 0
    }

    private var activeZoneRangeLabel: String {
        guard let zone = activeZoneSummary else { return "" }
        if zone.zone == 1 {
            return "<\(zone.upperBoundBPM)"
        }
        if zone.zone == 5 {
            return "\(zone.lowerBoundBPM)+"
        }
        return "\(zone.lowerBoundBPM)–\(zone.upperBoundBPM)"
    }

    private func progressWithinZone(_ zone: HeartRateZoneSummary) -> CGFloat {
        guard let bpm = store.heartRateTracker.currentHeartRate else { return 0.5 }
        let lower: Double = zone.zone == 1 ? Double(store.heartRateTracker.restingHeartRate) : Double(zone.lowerBoundBPM)
        let upper = Double(zone.upperBoundBPM)
        guard upper > lower else { return 0.5 }
        let normalized = (bpm - lower) / (upper - lower)
        return CGFloat(min(1.0, max(0.0, normalized)))
    }

    private var formattedCurrentHeartRate: String {
        guard let bpm = store.heartRateTracker.currentHeartRate else { return "--" }
        return "\(Int(bpm.rounded()))"
    }

    private var formattedAverageHeartRate: String {
        guard let avg = store.heartRateTracker.averageHeartRate else { return "--" }
        return "\(Int(avg.rounded()))"
    }
}
