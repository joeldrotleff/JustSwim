import SwiftUI

struct SwimmingDuckView: View {
    let duckWidth: CGFloat
    let waterHeight: CGFloat
    let waveHeight: CGFloat

    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let duckAspectRatio: CGFloat = 301.0 / 360.0
    private let submergedFraction: CGFloat = 0.2
    private let wavesAcrossDuck: CGFloat = 1.6
    private let waveSecondsPerCycle: Double = 1.8

    var body: some View {
        let isStill = isLuminanceReduced || reduceMotion
        TimelineView(.animation(paused: isStill)) { context in
            scene(phase: isStill ? 0 : wavePhase(at: context.date))
        }
        .frame(height: duckWidth * duckAspectRatio * (1 - submergedFraction) + waterHeight + waveHeight)
        .accessibilityHidden(true)
    }

    private func scene(phase: Double) -> some View {
        GeometryReader { proxy in
            let wave = WaterWave(
                phase: phase,
                height: waveHeight,
                wavelength: duckWidth * wavesAcrossDuck
            )
            let duckHeight = duckWidth * duckAspectRatio
            let centerX = proxy.size.width / 2
            let waterTop = proxy.size.height - waterHeight - waveHeight

            ZStack(alignment: .topLeading) {
                Image(.duck)
                    .resizable()
                    .frame(width: duckWidth, height: duckHeight)
                    .rotationEffect(.radians(wave.slope(atX: centerX) * 0.5), anchor: .bottom)
                    .offset(
                        x: centerX - duckWidth / 2,
                        y: waterTop + wave.crestY(atX: centerX) - duckHeight * (1 - submergedFraction)
                    )

                Group {
                    wave
                        .fill(LinearGradient(colors: [SwimPalette.waterTop, SwimPalette.waterBottom], startPoint: .top, endPoint: .bottom))
                    wave.crest
                        .stroke(.white, style: StrokeStyle(lineWidth: max(1.5, waveHeight * 0.6), lineCap: .round))
                }
                .frame(width: proxy.size.width, height: waterHeight + waveHeight)
                .offset(y: waterTop)
            }
        }
    }

    private func wavePhase(at date: Date) -> Double {
        date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: waveSecondsPerCycle) / waveSecondsPerCycle * 2 * .pi
    }
}

struct DuckBadge: View {
    let size: CGFloat

    var body: some View {
        SwimmingDuckView(duckWidth: size * 0.7, waterHeight: size * 0.22, waveHeight: size * 0.05)
            .frame(width: size, height: size, alignment: .bottom)
            .background(SwimPalette.badgeSky)
            .clipShape(Circle())
    }
}

private nonisolated struct WaterWave: Shape {
    let phase: Double
    let height: CGFloat
    let wavelength: CGFloat

    var crest: WaveCrest {
        WaveCrest(wave: self)
    }

    func crestY(atX x: CGFloat) -> CGFloat {
        height / 2 * (1 + sin(angle(atX: x)))
    }

    func slope(atX x: CGFloat) -> Double {
        Double(height / 2 * cos(angle(atX: x)) * 2 * .pi / wavelength)
    }

    func path(in rect: CGRect) -> Path {
        var path = crestPath(width: rect.width)
        path.addLine(to: CGPoint(x: rect.width, y: rect.height))
        path.addLine(to: CGPoint(x: 0, y: rect.height))
        path.closeSubpath()
        return path
    }

    func crestPath(width: CGFloat) -> Path {
        Path { path in
            path.move(to: CGPoint(x: 0, y: crestY(atX: 0)))
            for x in stride(from: CGFloat(2), through: width, by: 2) {
                path.addLine(to: CGPoint(x: x, y: crestY(atX: x)))
            }
        }
    }

    private func angle(atX x: CGFloat) -> CGFloat {
        x / wavelength * 2 * .pi + CGFloat(phase)
    }
}

private nonisolated struct WaveCrest: Shape {
    let wave: WaterWave

    func path(in rect: CGRect) -> Path {
        wave.crestPath(width: rect.width)
    }
}
