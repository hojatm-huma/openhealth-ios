import Foundation

struct SampleSource: Sendable, Hashable {
    var bundleID: String
    var name: String
    var productType: String = ""
}

struct HealthSample: Sendable {
    var uuid: UUID
    var typeIdentifier: String
    var source: SampleSource
    var start: Date
    var end: Date
    var timeZone: String?
    var metadata: String?
    var body: Body

    enum Body: Sendable {
        case quantity(QuantityValue)
        case category(Int)
        case correlation([HealthSample])
        case workout(WorkoutValue)
        case route
    }
}

struct QuantityValue: Sendable, Hashable {
    var value: Double
    var count: Int = 1
    var minimum: Double?
    var maximum: Double?
}

struct WorkoutValue: Sendable {
    var activityType: Int
    var duration: TimeInterval
    var activities: [WorkoutActivityValue] = []
    var events: [WorkoutEventValue] = []
    var statistics: [WorkoutStatisticValue] = []
}

struct WorkoutActivityValue: Sendable {
    var uuid: UUID
    var activityType: Int
    var start: Date
    var end: Date?
    var duration: TimeInterval
    var events: [WorkoutEventValue] = []
    var statistics: [WorkoutStatisticValue] = []
}

struct WorkoutEventValue: Sendable, Hashable {
    var type: Int
    var start: Date
    var end: Date
}

struct WorkoutStatisticValue: Sendable, Hashable {
    var typeIdentifier: String
    var sum: Double?
    var average: Double?
    var minimum: Double?
    var maximum: Double?
}

struct RoutePoint: Sendable, Hashable {
    var time: Date
    var latitude: Double
    var longitude: Double
    var altitude: Double?
    var speed: Double?
}

struct SampleBatch: Sendable {
    var added: [HealthSample]
    var deleted: [UUID]
    var anchor: Data
    var hasMore: Bool
    var skipped = 0
}

protocol HealthSampleSource: Sendable {
    func requestReadAccess(to types: [HealthTypeDescriptor]) async throws
    func changes(for type: HealthTypeDescriptor, after anchor: Data?, limit: Int) async throws -> SampleBatch
    func routePoints(forRoute uuid: UUID) async throws -> [RoutePoint]
    func routeUUIDs(forWorkout uuid: UUID) async throws -> [UUID]
}
