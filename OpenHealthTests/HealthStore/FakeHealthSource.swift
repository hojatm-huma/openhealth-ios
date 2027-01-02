import Foundation
import GRDB
import Synchronization
@testable import OpenHealth

final class FakeHealthSource: HealthSampleSource {
    enum Change: Sendable {
        case add(HealthSample)
        case delete(UUID)
    }

    enum Failure: Sendable {
        case always
        case onCall(Int)
    }

    struct Call: Sendable, Equatable {
        var type: String
        var anchor: Int?
    }

    private struct State {
        var log: [String: [Change]] = [:]
        var failures: [String: Failure] = [:]
        var calls: [Call] = []
        var routePoints: [UUID: [RoutePoint]] = [:]
        var routeLinks: [UUID: [UUID]] = [:]
    }

    private let state = Mutex(State())
    let delay: Duration

    init(delay: Duration = .zero) {
        self.delay = delay
    }

    struct TestFailure: Error {}

    func add(_ samples: HealthSample...) {
        state.withLock { state in
            for sample in samples { state.log[sample.typeIdentifier, default: []].append(.add(sample)) }
        }
    }

    func delete(_ uuid: UUID, type: HealthTypeDescriptor) {
        state.withLock { $0.log[type.identifier, default: []].append(.delete(uuid)) }
    }

    func fail(_ type: HealthTypeDescriptor, _ failure: Failure) {
        state.withLock { $0.failures[type.identifier] = failure }
    }

    func setRoutePoints(_ points: [RoutePoint], for route: UUID) {
        state.withLock { $0.routePoints[route] = points }
    }

    func link(routes: [UUID], toWorkout workout: UUID) {
        state.withLock { $0.routeLinks[workout] = routes }
    }

    var calls: [Call] { state.withLock { $0.calls } }

    func calls(for type: HealthTypeDescriptor) -> [Call] { calls.filter { $0.type == type.identifier } }

    func requestReadAccess(to types: [HealthTypeDescriptor]) async throws {}

    func changes(for type: HealthTypeDescriptor, after anchor: Data?, limit: Int) async throws -> SampleBatch {
        let position = anchor.map { Int(String(decoding: $0, as: UTF8.self))! }
        let shouldFail = state.withLock { state in
            state.calls.append(Call(type: type.identifier, anchor: position))
            let number = state.calls.filter { $0.type == type.identifier }.count
            switch state.failures[type.identifier] {
            case .always: return true
            case .onCall(let n): return n == number
            case nil: return false
            }
        }
        if delay > .zero { try await Task.sleep(for: delay) }
        if shouldFail { throw TestFailure() }

        return state.withLock { state in
            let log = state.log[type.identifier] ?? []
            let start = position ?? 0
            let end = min(start + limit, log.count)
            let slice = log[start..<end]
            let deletedEver = Set(log.compactMap { if case .delete(let uuid) = $0 { uuid } else { nil } })
            return SampleBatch(
                added: slice.compactMap { if case .add(let sample) = $0, !deletedEver.contains(sample.uuid) { sample } else { nil } },
                deleted: slice.compactMap { if case .delete(let uuid) = $0 { uuid } else { nil } },
                anchor: Data(String(end).utf8),
                hasMore: end < log.count
            )
        }
    }

    func routePoints(forRoute uuid: UUID) async throws -> [RoutePoint] {
        state.withLock { $0.routePoints[uuid] ?? [] }
    }

    func routeUUIDs(forWorkout uuid: UUID) async throws -> [UUID] {
        state.withLock { $0.routeLinks[uuid] ?? [] }
    }
}

enum Fake {
    static let iPhone = SampleSource(bundleID: "com.apple.health.iphone", name: "iPhone", productType: "iPhone17,1")
    static let watch = SampleSource(bundleID: "com.apple.health.watch", name: "Apple Watch", productType: "Watch7,1")

    static func date(_ hour: Double, day: Int = 27) -> Date {
        var components = DateComponents(year: 2026, month: 12, day: day)
        components.hour = Int(hour)
        components.minute = Int((hour - Double(Int(hour))) * 60)
        return calendar.date(from: components)!
    }

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    static func quantity(
        _ type: HealthTypeDescriptor, _ value: Double, at hour: Double = 9, day: Int = 27,
        source: SampleSource = iPhone, uuid: UUID = UUID()
    ) -> HealthSample {
        HealthSample(
            uuid: uuid, typeIdentifier: type.identifier, source: source,
            start: date(hour, day: day), end: date(hour, day: day).addingTimeInterval(60),
            body: .quantity(QuantityValue(value: value))
        )
    }

    static func sleep(_ value: Int, uuid: UUID = UUID()) -> HealthSample {
        HealthSample(
            uuid: uuid, typeIdentifier: "HKCategoryTypeIdentifierSleepAnalysis", source: watch,
            start: date(1), end: date(7), body: .category(value)
        )
    }

    static func bloodPressure(_ systolic: Double, _ diastolic: Double, uuid: UUID = UUID(), halves: (UUID, UUID) = (UUID(), UUID())) -> HealthSample {
        HealthSample(
            uuid: uuid, typeIdentifier: "HKCorrelationTypeIdentifierBloodPressure", source: iPhone,
            start: date(8), end: date(8),
            body: .correlation([
                quantity(TestTypes.systolic, systolic, at: 8, uuid: halves.0),
                quantity(TestTypes.diastolic, diastolic, at: 8, uuid: halves.1),
            ])
        )
    }

    static func workout(uuid: UUID = UUID(), start: Double = 10, end: Double = 11) -> HealthSample {
        let middle = date((start + end) / 2)
        return HealthSample(
            uuid: uuid, typeIdentifier: HealthTypeDescriptor.workout.identifier, source: watch,
            start: date(start), end: date(end),
            body: .workout(WorkoutValue(
                activityType: 37,
                duration: date(end).timeIntervalSince(date(start)),
                activities: [
                    WorkoutActivityValue(
                        uuid: UUID(), activityType: 37, start: date(start), end: middle,
                        duration: middle.timeIntervalSince(date(start)),
                        events: [WorkoutEventValue(type: 1, start: date(start + 0.1), end: date(start + 0.1))],
                        statistics: [WorkoutStatisticValue(typeIdentifier: "HKQuantityTypeIdentifierHeartRate", average: 140, minimum: 100, maximum: 170)]
                    ),
                    WorkoutActivityValue(
                        uuid: UUID(), activityType: 52, start: middle, end: date(end),
                        duration: date(end).timeIntervalSince(middle)
                    ),
                ],
                events: [WorkoutEventValue(type: 3, start: middle, end: middle)],
                statistics: [
                    WorkoutStatisticValue(typeIdentifier: "HKQuantityTypeIdentifierActiveEnergyBurned", sum: 500),
                    WorkoutStatisticValue(typeIdentifier: "HKQuantityTypeIdentifierHeartRate", average: 135, minimum: 90, maximum: 170),
                    WorkoutStatisticValue(typeIdentifier: "HKQuantityTypeIdentifierNotInTheRegistry", sum: 1),
                ]
            ))
        )
    }

    static func route(uuid: UUID = UUID(), start: Double = 10, end: Double = 11) -> HealthSample {
        HealthSample(
            uuid: uuid, typeIdentifier: HealthTypeDescriptor.workoutRoute.identifier, source: watch,
            start: date(start), end: date(end), body: .route
        )
    }
}

enum TestTypes {
    static let steps = HealthTypeDescriptor.quantity("HKQuantityTypeIdentifierStepCount", unit: "count")
    static let heartRate = HealthTypeDescriptor.quantity("HKQuantityTypeIdentifierHeartRate", unit: "count/min")
    static let activeEnergy = HealthTypeDescriptor.quantity("HKQuantityTypeIdentifierActiveEnergyBurned", unit: "kcal")
    static let systolic = HealthTypeDescriptor.quantity("HKQuantityTypeIdentifierBloodPressureSystolic", unit: "mmHg")
    static let diastolic = HealthTypeDescriptor.quantity("HKQuantityTypeIdentifierBloodPressureDiastolic", unit: "mmHg")
    static let bloodPressure = HealthTypeDescriptor.correlation("HKCorrelationTypeIdentifierBloodPressure", members: [systolic, diastolic])

    static let synced: [HealthTypeDescriptor] = [
        steps, heartRate, bloodPressure, HealthTypeRegistry.sleep, .workout, .workoutRoute,
    ]

    static func add(_ types: [HealthTypeDescriptor], to database: HealthDatabase) throws {
        try database.writer.write { db in
            for type in types {
                try db.execute(
                    sql: "INSERT OR IGNORE INTO sample_type (identifier, kind, unit) VALUES (?, ?, ?)",
                    arguments: [type.identifier, type.kind.rawValue, type.unit]
                )
            }
        }
    }

    static func seed(_ database: HealthDatabase) throws {
        try add(synced + [activeEnergy, systolic, diastolic], to: database)
    }
}
