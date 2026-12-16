import Foundation

public struct IntervalCountdownState: Equatable, Sendable {
    public enum LitLight: Equatable, Sendable {
        case none
        case red
        case yellow
        case green
    }

    public let isVisible: Bool
    public let litLight: LitLight
    public let secondsToMark: TimeInterval
    public let targetMarkElapsed: TimeInterval

    public init(
        isVisible: Bool,
        litLight: LitLight,
        secondsToMark: TimeInterval,
        targetMarkElapsed: TimeInterval
    ) {
        self.isVisible = isVisible
        self.litLight = litLight
        self.secondsToMark = secondsToMark
        self.targetMarkElapsed = targetMarkElapsed
    }

    public var isRedLit: Bool {
        litLight == .red
    }

    public var isYellowLit: Bool {
        litLight == .yellow
    }

    public var isGreenLit: Bool {
        litLight == .green
    }

    public var showsGoText: Bool {
        isVisible && secondsToMark == 0
    }

    public static let hidden = IntervalCountdownState(
        isVisible: false,
        litLight: .none,
        secondsToMark: 15,
        targetMarkElapsed: 15
    )

    public static func evaluate(
        elapsed: TimeInterval,
        intervalSeconds: TimeInterval = 15.0,
        leadWindowSeconds: TimeInterval = 3.0,
        greenHoldSeconds: TimeInterval = 1.5
    ) -> IntervalCountdownState {
        guard elapsed >= 0, intervalSeconds > leadWindowSeconds else {
            return .hidden
        }

        let previousMark = floor(elapsed / intervalSeconds) * intervalSeconds
        let remainder = elapsed - previousMark
        let nextMark = previousMark + intervalSeconds

        if previousMark >= intervalSeconds, remainder < greenHoldSeconds {
            return IntervalCountdownState(
                isVisible: true,
                litLight: .green,
                secondsToMark: 0,
                targetMarkElapsed: previousMark
            )
        }

        let secondsLeft = intervalSeconds - remainder
        guard secondsLeft <= leadWindowSeconds else {
            return .hidden
        }

        let light: LitLight
        if secondsLeft > 2.0 {
            light = .red
        } else if secondsLeft > 1.0 {
            light = .yellow
        } else {
            light = .green
        }

        return IntervalCountdownState(
            isVisible: true,
            litLight: light,
            secondsToMark: secondsLeft,
            targetMarkElapsed: nextMark
        )
    }
}
