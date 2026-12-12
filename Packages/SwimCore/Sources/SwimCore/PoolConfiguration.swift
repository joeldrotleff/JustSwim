import Foundation

public enum PoolUnit: String, Codable, CaseIterable, Sendable, Hashable, Identifiable {
    case yards
    case meters

    public var id: String {
        rawValue
    }

    public var shortLabel: String {
        switch self {
        case .yards: "yd"
        case .meters: "m"
        }
    }

    public var displayName: String {
        switch self {
        case .yards: "Yards"
        case .meters: "Meters"
        }
    }

    public var paceUnitLabel: String {
        switch self {
        case .yards: "100y"
        case .meters: "100m"
        }
    }

    public var metersPerUnit: Double {
        switch self {
        case .yards: 0.9144
        case .meters: 1.0
        }
    }
}

public struct PoolConfiguration: Codable, Equatable, Hashable, Sendable {
    public var length: Int
    public var unit: PoolUnit

    public init(length: Int, unit: PoolUnit) {
        self.length = max(1, length)
        self.unit = unit
    }

    public static let defaultPool = PoolConfiguration(length: 25, unit: .yards)

    public static let presets: [PoolConfiguration] = [
        PoolConfiguration(length: 25, unit: .yards),
        PoolConfiguration(length: 25, unit: .meters),
        PoolConfiguration(length: 50, unit: .meters),
    ]

    public var lengthInMeters: Double {
        Double(length) * unit.metersPerUnit
    }

    public var displayTitle: String {
        "\(length) \(unit.shortLabel)"
    }
}
