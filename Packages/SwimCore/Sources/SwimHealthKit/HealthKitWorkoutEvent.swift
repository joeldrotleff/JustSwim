import Foundation
import HealthKit
import SwimCore

public extension AdjustedWorkoutInterval {
    func healthKitEvent(start: Date, end: Date) -> HKWorkoutEvent? {
        switch kind {
        case .lap:
            return HKWorkoutEvent(
                type: .lap,
                dateInterval: DateInterval(start: start, end: end),
                metadata: [HKMetadataKeySwimmingStrokeStyle: strokeStyle.healthKitStrokeStyle.rawValue]
            )
        case .segment:
            guard end > start else { return nil }
            return HKWorkoutEvent(
                type: .segment,
                dateInterval: DateInterval(start: start, end: end),
                metadata: nil
            )
        default:
            return nil
        }
    }
}

public extension WorkoutDebugRecord {
    var averageSwimmingSpeed: HKQuantity? {
        guard totalDistance > 0, swimmingTime > 0 else { return nil }
        return HKQuantity(
            unit: pool.unit.healthKitUnit.unitDivided(by: .second()),
            doubleValue: Double(totalDistance) / swimmingTime
        )
    }
}

public extension PoolUnit {
    var healthKitUnit: HKUnit {
        switch self {
        case .yards: .yard()
        case .meters: .meter()
        }
    }
}

public extension SwimStrokeStyle {
    var healthKitStrokeStyle: HKSwimmingStrokeStyle {
        switch self {
        case .unknown: .unknown
        case .mixed: .mixed
        case .freestyle: .freestyle
        case .backstroke: .backstroke
        case .breaststroke: .breaststroke
        case .butterfly: .butterfly
        case .kickboard: .kickboard
        }
    }
}
