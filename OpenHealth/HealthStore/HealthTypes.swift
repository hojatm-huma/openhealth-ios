import Foundation

enum SampleKind: String, Sendable, Hashable {
    case quantity, category, correlation, workout, route
}

struct HealthTypeDescriptor: Sendable, Hashable {
    let identifier: String
    let kind: SampleKind
    let unit: String?
    var members: [HealthTypeDescriptor] = []

    static func quantity(_ identifier: String, unit: String) -> Self {
        Self(identifier: identifier, kind: .quantity, unit: unit)
    }

    static func category(_ identifier: String) -> Self {
        Self(identifier: identifier, kind: .category, unit: nil)
    }

    static func correlation(_ identifier: String, members: [HealthTypeDescriptor] = []) -> Self {
        Self(identifier: identifier, kind: .correlation, unit: nil, members: members)
    }

    static let workout = Self(identifier: "HKWorkoutTypeIdentifier", kind: .workout, unit: nil)
    static let workoutRoute = Self(identifier: "HKWorkoutRouteTypeIdentifier", kind: .route, unit: nil)
}

enum HealthTypeRegistry {
    static let restingHeartRate = HealthTypeDescriptor.quantity("HKQuantityTypeIdentifierRestingHeartRate", unit: "count/min")
    static let heartRateVariability = HealthTypeDescriptor.quantity("HKQuantityTypeIdentifierHeartRateVariabilitySDNN", unit: "ms")
    static let sleep = HealthTypeDescriptor.category("HKCategoryTypeIdentifierSleepAnalysis")

    static let synced: [HealthTypeDescriptor] = [restingHeartRate, heartRateVariability, sleep]

    static let all: [HealthTypeDescriptor] = synced

    static func descriptor(for identifier: String) -> HealthTypeDescriptor? {
        all.first { $0.identifier == identifier }
    }
}
