import CoreLocation
import Foundation
import HealthKit
import os

final class HealthKitSampleSource: HealthSampleSource {
    private let store: HKHealthStore
    private static let log = Logger(subsystem: "health.openhealth.OpenHealth", category: "HealthSync")

    init(store: HKHealthStore = HKHealthStore()) {
        self.store = store
    }

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    enum SourceError: Error {
        case unsupportedType(String)
        case incompatibleUnit(type: String, unit: String)
        case notFound
    }

    func requestReadAccess(to types: [HealthTypeDescriptor]) async throws {
        try await store.requestAuthorization(toShare: [], read: readTypes(types))
    }

    private func readTypes(_ types: [HealthTypeDescriptor]) throws -> Set<HKObjectType> {
        var result = Set<HKObjectType>()
        for type in types {
            if type.kind == .correlation {
                for member in type.members { result.insert(try sampleType(member)) }
            } else {
                result.insert(try sampleType(type))
            }
        }
        return result
    }

    private func sampleType(_ type: HealthTypeDescriptor) throws -> HKSampleType {
        let result: HKSampleType? = switch type.kind {
        case .quantity: HKObjectType.quantityType(forIdentifier: HKQuantityTypeIdentifier(rawValue: type.identifier))
        case .category: HKObjectType.categoryType(forIdentifier: HKCategoryTypeIdentifier(rawValue: type.identifier))
        case .correlation: HKObjectType.correlationType(forIdentifier: HKCorrelationTypeIdentifier(rawValue: type.identifier))
        case .workout: HKObjectType.workoutType()
        case .route: HKSeriesType.workoutRoute()
        }
        guard let result else { throw SourceError.unsupportedType(type.identifier) }
        return result
    }

    func changes(for type: HealthTypeDescriptor, after anchor: Data?, limit: Int) async throws -> SampleBatch {
        let query = HKAnchoredObjectQueryDescriptor(
            predicates: [.sample(type: try sampleType(type))],
            anchor: decodeAnchor(anchor, for: type),
            limit: limit
        )
        let result = try await query.result(for: store)
        var added: [HealthSample] = []
        var skipped = 0
        for sample in result.addedSamples {
            do {
                added.append(try Self.convert(sample))
            } catch {
                Self.log.error("Skipped a \(type.identifier, privacy: .public) sample: \(String(describing: error), privacy: .public)")
                skipped += 1
            }
        }
        return SampleBatch(
            added: added,
            deleted: result.deletedObjects.map(\.uuid),
            anchor: try NSKeyedArchiver.archivedData(withRootObject: result.newAnchor, requiringSecureCoding: true),
            hasMore: result.addedSamples.count + result.deletedObjects.count >= limit,
            skipped: skipped
        )
    }

    private func decodeAnchor(_ data: Data?, for type: HealthTypeDescriptor) -> HKQueryAnchor? {
        guard let data else { return nil }
        if let anchor = try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: data) {
            return anchor
        }
        Self.log.error("Unreadable anchor for \(type.identifier, privacy: .public): reading from the beginning")
        return nil
    }

    func routePoints(forRoute uuid: UUID) async throws -> [RoutePoint] {
        let routes = try await HKSampleQueryDescriptor(
            predicates: [.workoutRoute(HKQuery.predicateForObject(with: uuid))],
            sortDescriptors: [],
            limit: 1
        ).result(for: store)
        guard let route = routes.first else { return [] }
        var points: [RoutePoint] = []
        for try await location in HKWorkoutRouteQueryDescriptor(route).results(for: store) {
            points.append(RoutePoint(
                time: location.timestamp,
                latitude: location.coordinate.latitude,
                longitude: location.coordinate.longitude,
                altitude: location.verticalAccuracy >= 0 ? location.altitude : nil,
                speed: location.speed >= 0 ? location.speed : nil
            ))
        }
        return points
    }

    func routeUUIDs(forWorkout uuid: UUID) async throws -> [UUID] {
        let workouts = try await HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForObject(with: uuid))],
            sortDescriptors: [],
            limit: 1
        ).result(for: store)
        guard let workout = workouts.first else { return [] }
        return try await HKSampleQueryDescriptor(
            predicates: [.workoutRoute(HKQuery.predicateForObjects(from: workout))],
            sortDescriptors: []
        ).result(for: store).map(\.uuid)
    }

    static func convert(_ sample: HKSample) throws -> HealthSample {
        let revision = sample.sourceRevision
        return HealthSample(
            uuid: sample.uuid,
            typeIdentifier: sample.sampleType.identifier,
            source: SampleSource(
                bundleID: revision.source.bundleIdentifier,
                name: revision.source.name,
                productType: revision.productType ?? ""
            ),
            start: sample.startDate,
            end: sample.endDate,
            timeZone: sample.metadata?[HKMetadataKeyTimeZone] as? String,
            metadata: json(sample.metadata),
            body: try body(of: sample)
        )
    }

    private static func body(of sample: HKSample) throws -> HealthSample.Body {
        switch sample {
        case let quantity as HKQuantitySample:
            let unit = try unit(for: quantity.quantityType.identifier, compatibleWith: quantity.quantity)
            var value = QuantityValue(value: quantity.quantity.doubleValue(for: unit), count: quantity.count)
            if let discrete = quantity as? HKDiscreteQuantitySample, discrete.count > 1 {
                value.minimum = discrete.minimumQuantity.doubleValue(for: unit)
                value.maximum = discrete.maximumQuantity.doubleValue(for: unit)
            }
            return .quantity(value)
        case let category as HKCategorySample:
            return .category(category.value)
        case let correlation as HKCorrelation:
            return .correlation(try correlation.objects
                .sorted { $0.uuid.uuidString < $1.uuid.uuidString }
                .map(convert))
        case let workout as HKWorkout:
            return .workout(self.workout(workout))
        case is HKWorkoutRoute:
            return .route
        default:
            throw SourceError.unsupportedType(sample.sampleType.identifier)
        }
    }

    private static func workout(_ workout: HKWorkout) -> WorkoutValue {
        let activities = workout.workoutActivities.map { activity in
            WorkoutActivityValue(
                uuid: activity.uuid,
                activityType: Int(activity.workoutConfiguration.activityType.rawValue),
                start: activity.startDate,
                end: activity.endDate,
                duration: activity.duration,
                events: activity.workoutEvents.map(event),
                statistics: statistics(activity.allStatistics)
            )
        }
        let activityEvents = Set(activities.flatMap(\.events))
        return WorkoutValue(
            activityType: Int(workout.workoutActivityType.rawValue),
            duration: workout.duration,
            activities: activities,
            events: (workout.workoutEvents ?? []).map(event).filter { !activityEvents.contains($0) },
            statistics: statistics(workout.allStatistics)
        )
    }

    private static func event(_ event: HKWorkoutEvent) -> WorkoutEventValue {
        WorkoutEventValue(type: event.type.rawValue, start: event.dateInterval.start, end: event.dateInterval.end)
    }

    private static func statistics(_ all: [HKQuantityType: HKStatistics]) -> [WorkoutStatisticValue] {
        all.compactMap { type, statistics in
            guard let unitString = HealthTypeRegistry.descriptor(for: type.identifier)?.unit else { return nil }
            let unit = HKUnit(from: unitString)
            guard type.is(compatibleWith: unit) else { return nil }
            return WorkoutStatisticValue(
                typeIdentifier: type.identifier,
                sum: statistics.sumQuantity()?.doubleValue(for: unit),
                average: statistics.averageQuantity()?.doubleValue(for: unit),
                minimum: statistics.minimumQuantity()?.doubleValue(for: unit),
                maximum: statistics.maximumQuantity()?.doubleValue(for: unit)
            )
        }
        .sorted { $0.typeIdentifier < $1.typeIdentifier }
    }

    private static func unit(for identifier: String, compatibleWith quantity: HKQuantity) throws -> HKUnit {
        guard let unitString = HealthTypeRegistry.descriptor(for: identifier)?.unit else {
            throw SyncError.unknownType(identifier)
        }
        let unit = HKUnit(from: unitString)
        guard quantity.is(compatibleWith: unit) else {
            throw SourceError.incompatibleUnit(type: identifier, unit: unitString)
        }
        return unit
    }

    static func json(_ metadata: [String: Any]?) -> String? {
        guard let metadata, !metadata.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        var object: [String: Any] = [:]
        for (key, value) in metadata {
            switch value {
            case let date as Date: object[key] = formatter.string(from: date)
            case let quantity as HKQuantity: object[key] = quantity.description
            case let string as String: object[key] = string
            case let number as NSNumber: object[key] = number.doubleValue.isFinite ? number : number.stringValue
            default: object[key] = String(describing: value)
            }
        }
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}
