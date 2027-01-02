import Foundation
import GRDB

struct SampleWriter {
    let db: Database
    private var typeIDs: [String: Int64] = [:]
    private var sourceIDs: [SampleSource: Int64] = [:]

    init(_ db: Database) throws {
        self.db = db
        let rows = try Row.fetchAll(db, sql: "SELECT identifier, id FROM sample_type")
        for row in rows { typeIDs[row["identifier"]] = row["id"] }
    }

    static func isRegistered(_ type: HealthTypeDescriptor, in db: Database) throws -> Bool {
        try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM sample_type WHERE identifier = ?)", arguments: [type.identifier]) ?? false
    }

    static func anchor(for type: HealthTypeDescriptor, in db: Database) throws -> Data? {
        try Data.fetchOne(db, sql: "SELECT anchor FROM sample_type WHERE identifier = ?", arguments: [type.identifier])
    }

    static func saveAnchor(_ anchor: Data, syncedAt: Date?, for type: HealthTypeDescriptor, in db: Database) throws {
        if let syncedAt {
            try db.execute(
                sql: "UPDATE sample_type SET anchor = ?, synced_at = ? WHERE identifier = ?",
                arguments: [anchor, syncedAt.timeIntervalSince1970, type.identifier]
            )
        } else {
            try db.execute(
                sql: "UPDATE sample_type SET anchor = ? WHERE identifier = ?",
                arguments: [anchor, type.identifier]
            )
        }
    }

    static func exists(_ uuid: UUID, in db: Database) throws -> Bool {
        try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM sample WHERE uuid = ?)", arguments: [uuid.uuidString]) ?? false
    }

    mutating func apply(_ batch: SampleBatch, routePoints: [UUID: [RoutePoint]]) throws -> (added: Int, deleted: Int, skipped: Int) {
        var added = 0
        var skipped = 0
        for sample in batch.added {
            do {
                var inserted = false
                try db.inSavepoint {
                    inserted = try insert(sample, routePoints: routePoints) != nil
                    return .commit
                }
                if inserted { added += 1 }
            } catch where Self.isSampleSpecific(error) {
                sourceIDs = [:]
                skipped += 1
            }
        }
        var deleted = 0
        for uuid in batch.deleted where try delete(uuid) {
            deleted += 1
        }
        return (added, deleted, skipped)
    }

    private static func isSampleSpecific(_ error: any Error) -> Bool {
        if error is SyncError { return true }
        if let error = error as? DatabaseError { return error.resultCode == .SQLITE_CONSTRAINT }
        return false
    }

    @discardableResult
    mutating func insert(_ sample: HealthSample, routePoints: [UUID: [RoutePoint]] = [:]) throws -> Int64? {
        guard try !Self.exists(sample.uuid, in: db) else { return nil }
        let typeID = try typeID(sample.typeIdentifier)
        let sourceID = try sourceID(sample.source)
        try db.execute(
            sql: """
                INSERT INTO sample (uuid, type_id, source_id, start_time, end_time, time_zone, metadata)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                sample.uuid.uuidString, typeID, sourceID,
                sample.start.timeIntervalSince1970, max(sample.end, sample.start).timeIntervalSince1970,
                sample.timeZone, sample.metadata,
            ]
        )
        let id = db.lastInsertedRowID

        switch sample.body {
        case .quantity(let quantity):
            try db.execute(
                sql: "INSERT INTO quantity_sample (sample_id, value, count, minimum, maximum) VALUES (?, ?, ?, ?, ?)",
                arguments: [id, quantity.value, quantity.count, quantity.minimum, quantity.maximum]
            )
        case .category(let value):
            try db.execute(sql: "INSERT INTO category_sample (sample_id, value) VALUES (?, ?)", arguments: [id, value])
        case .correlation(let children):
            for child in children {
                let childID = try insert(child) ?? rowID(of: child.uuid)
                try db.execute(
                    sql: "INSERT OR IGNORE INTO correlation_member (parent_id, child_id) VALUES (?, ?)",
                    arguments: [id, childID]
                )
            }
        case .workout(let workout):
            try insertWorkout(workout, sampleID: id)
        case .route:
            try db.execute(sql: "INSERT INTO workout_route (sample_id, workout_id) VALUES (?, NULL)", arguments: [id])
            for point in routePoints[sample.uuid] ?? [] {
                try db.execute(
                    sql: """
                        INSERT OR IGNORE INTO route_point (route_id, time, latitude, longitude, altitude, speed)
                        VALUES (?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [id, point.time.timeIntervalSince1970, point.latitude, point.longitude, point.altitude, point.speed]
                )
            }
        }
        return id
    }

    private mutating func insertWorkout(_ workout: WorkoutValue, sampleID: Int64) throws {
        try db.execute(
            sql: "INSERT INTO workout (sample_id, activity_type, duration_s) VALUES (?, ?, ?)",
            arguments: [sampleID, workout.activityType, workout.duration]
        )
        for event in workout.events {
            try insertEvent(event, workoutID: sampleID, activityID: nil)
        }
        try insertStatistics(workout.statistics, workoutID: sampleID, activityID: nil)

        for activity in workout.activities {
            try db.execute(
                sql: """
                    INSERT INTO workout_activity (uuid, workout_id, activity_type, start_time, end_time, duration_s)
                    VALUES (?, ?, ?, ?, ?, ?)
                    """,
                arguments: [
                    activity.uuid.uuidString, sampleID, activity.activityType,
                    activity.start.timeIntervalSince1970, activity.end?.timeIntervalSince1970, activity.duration,
                ]
            )
            let activityID = db.lastInsertedRowID
            for event in activity.events {
                try insertEvent(event, workoutID: sampleID, activityID: activityID)
            }
            try insertStatistics(activity.statistics, workoutID: sampleID, activityID: activityID)
        }
    }

    private func insertEvent(_ event: WorkoutEventValue, workoutID: Int64, activityID: Int64?) throws {
        try db.execute(
            sql: "INSERT INTO workout_event (workout_id, activity_id, type, start_time, end_time) VALUES (?, ?, ?, ?, ?)",
            arguments: [
                workoutID, activityID, event.type,
                event.start.timeIntervalSince1970, max(event.end, event.start).timeIntervalSince1970,
            ]
        )
    }

    private func insertStatistics(_ statistics: [WorkoutStatisticValue], workoutID: Int64, activityID: Int64?) throws {
        for statistic in statistics {
            guard let typeID = typeIDs[statistic.typeIdentifier] else { continue }
            try db.execute(
                sql: """
                    INSERT OR IGNORE INTO workout_statistic (workout_id, activity_id, type_id, sum, average, minimum, maximum)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    """,
                arguments: [workoutID, activityID, typeID, statistic.sum, statistic.average, statistic.minimum, statistic.maximum]
            )
        }
    }

    func delete(_ uuid: UUID) throws -> Bool {
        guard let id = try Int64.fetchOne(db, sql: "SELECT id FROM sample WHERE uuid = ?", arguments: [uuid.uuidString]) else {
            return false
        }
        let children = try Int64.fetchAll(db, sql: "SELECT child_id FROM correlation_member WHERE parent_id = ?", arguments: [id])
        try db.execute(sql: "DELETE FROM sample WHERE id = ?", arguments: [id])
        for child in children {
            try db.execute(
                sql: "DELETE FROM sample WHERE id = ? AND NOT EXISTS (SELECT 1 FROM correlation_member WHERE child_id = ?)",
                arguments: [child, child]
            )
        }
        return true
    }

    private func typeID(_ identifier: String) throws -> Int64 {
        guard let id = typeIDs[identifier] else { throw SyncError.unknownType(identifier) }
        return id
    }

    private func rowID(of uuid: UUID) throws -> Int64 {
        try Int64.fetchOne(db, sql: "SELECT id FROM sample WHERE uuid = ?", arguments: [uuid.uuidString])!
    }

    private mutating func sourceID(_ source: SampleSource) throws -> Int64 {
        if let id = sourceIDs[source] { return id }
        try db.execute(
            sql: "INSERT OR IGNORE INTO source (bundle_id, name, product_type) VALUES (?, ?, ?)",
            arguments: [source.bundleID, source.name, source.productType]
        )
        let id = try Int64.fetchOne(
            db,
            sql: "SELECT id FROM source WHERE bundle_id = ? AND name = ? AND product_type = ?",
            arguments: [source.bundleID, source.name, source.productType]
        )!
        sourceIDs[source] = id
        return id
    }

    static func unmatchedRouteWorkouts(in db: Database) throws -> [UUID] {
        try String.fetchAll(db, sql: """
            SELECT DISTINCT w.uuid FROM workout_route r
            JOIN sample rs ON rs.id = r.sample_id
            JOIN workout ON TRUE
            JOIN sample w ON w.id = workout.sample_id
                AND w.start_time < rs.end_time AND w.end_time > rs.start_time
            WHERE r.workout_id IS NULL
            """).compactMap(UUID.init(uuidString:))
    }

    static func link(routes: [UUID], toWorkout workout: UUID, in db: Database) throws -> Int {
        guard let workoutID = try Int64.fetchOne(
            db,
            sql: "SELECT sample_id FROM workout JOIN sample ON sample.id = workout.sample_id WHERE sample.uuid = ?",
            arguments: [workout.uuidString]
        ) else { return 0 }
        var linked = 0
        for route in routes {
            try db.execute(
                sql: """
                    UPDATE workout_route SET workout_id = ?
                    WHERE workout_id IS NULL AND sample_id = (SELECT id FROM sample WHERE uuid = ?)
                    """,
                arguments: [workoutID, route.uuidString]
            )
            linked += db.changesCount
        }
        return linked
    }
}

enum SyncError: Error, Equatable {
    case unknownType(String)
}
