import SwiftUI

enum SwimPalette {
    static let workoutYellow = Color(red: 0.98, green: 0.92, blue: 0.14)
    static let poolCyan = Color(red: 0.18, green: 0.85, blue: 1.0)
    static let workoutGreen = Color(red: 0.68, green: 0.99, blue: 0.16)
    static let endCapsuleFill = Color(red: 0.42, green: 0.13, blue: 0.13)
    static let pauseCapsuleFill = Color(red: 0.44, green: 0.43, blue: 0.11)
    static let neutralCapsuleFill = Color.white.opacity(0.14)
    static let heartRed = Color(red: 1.0, green: 0.22, blue: 0.26)
    static let warningAmber = Color(red: 1.0, green: 0.62, blue: 0.08)
    static let waterTop = Color(red: 0.16, green: 0.78, blue: 0.97)
    static let waterBottom = Color(red: 0.02, green: 0.45, blue: 0.86)
    static let badgeSky = Color(red: 0.05, green: 0.2, blue: 0.36)

    static func zoneColor(_ zone: Int) -> Color {
        switch zone {
        case 1: Color(red: 0.25, green: 0.72, blue: 1.0)
        case 2: Color(red: 0.20, green: 0.84, blue: 0.45)
        case 3: Color(red: 0.99, green: 0.84, blue: 0.08)
        case 4: Color(red: 1.0, green: 0.58, blue: 0.04)
        default: Color(red: 1.0, green: 0.23, blue: 0.28)
        }
    }
}
