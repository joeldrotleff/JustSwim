import Foundation

public enum TrafficLight: Equatable, Sendable {
    case red
    case yellow
    case green
}

public struct SetStartCountdown: Equatable, Sendable {
    public static let startingSeconds = 3

    public let secondsLeft: Int

    public init(secondsLeft: Int) {
        self.secondsLeft = secondsLeft
    }

    public var isGo: Bool {
        secondsLeft <= 0
    }

    public var litLight: TrafficLight {
        switch secondsLeft {
        case 3...: .red
        case 2: .yellow
        default: .green
        }
    }

    public var label: String {
        isGo ? "GO" : "\(secondsLeft)"
    }
}
