import Foundation
import GRDB
import os

struct SyncReport: Sendable, Equatable {
    enum Outcome: Sendable, Equatable {
        case synced(added: Int, deleted: Int, skipped: Int = 0)
        case failed(String)
    }

    var outcomes: [String: Outcome] = [:]
    var routesLinked = 0

    var failedTypes: Set<String> {
        Set(outcomes.compactMap { if case .failed = $0.value { $0.key } else { nil } })
    }
}

actor SyncEngine {
    private let openDatabase: @Sendable () throws -> HealthDatabase
    private var database: HealthDatabase?
    private let source: any HealthSampleSource
    private let types: [HealthTypeDescriptor]
    private let batchSize: Int
    private let now: @Sendable () -> Date
    private var running: Task<SyncReport, Never>?

    private static let log = Logger(subsystem: "health.openhealth.OpenHealth", category: "HealthSync")

    init(
        openDatabase: @escaping @Sendable () throws -> HealthDatabase,
        source: any HealthSampleSource,
        types: [HealthTypeDescriptor] = HealthTypeRegistry.synced,
        batchSize: Int = 1000,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.openDatabase = openDatabase
        self.source = source
        self.types = types
        self.batchSize = batchSize
        self.now = now
    }

    init(
        database: HealthDatabase,
        source: any HealthSampleSource,
        types: [HealthTypeDescriptor] = HealthTypeRegistry.synced,
        batchSize: Int = 1000,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.init(openDatabase: { database }, source: source, types: types, batchSize: batchSize, now: now)
    }

    func requestAccessAndSync() async throws -> SyncReport {
        try await source.requestReadAccess(to: types)
        return await sync()
    }

    func sync() async -> SyncReport {
        if let running { return await running.value }
        let task = Task { await run() }
        running = task
        return await task.value
    }

    private func run() async -> SyncReport {
        defer { running = nil }
        var report = SyncReport()
        let database: HealthDatabase
        do {
            database = try openedDatabase()
        } catch {
            Self.log.error("Couldn't open the Health database: \(String(describing: error), privacy: .public)")
            for type in types { report.outcomes[type.identifier] = .failed(String(describing: error)) }
            return report
        }
        for type in types {
            do {
                report.outcomes[type.identifier] = try await sync(type, in: database)
            } catch {
                Self.log.error("\(type.identifier, privacy: .public) failed: \(String(describing: error), privacy: .public)")
                report.outcomes[type.identifier] = .failed(String(describing: error))
            }
        }

        do {
            report.routesLinked = try await linkRoutes(in: database)
        } catch {
            Self.log.error("Couldn't link routes: \(String(describing: error), privacy: .public)")
        }
        return report
    }

    private func openedDatabase() throws -> HealthDatabase {
        if let database { return database }
        let opened = try openDatabase()
        database = opened
        return opened
    }

    private func sync(_ type: HealthTypeDescriptor, in database: HealthDatabase) async throws -> SyncReport.Outcome {
        var anchor = try await database.writer.read { db in
            guard try SampleWriter.isRegistered(type, in: db) else { throw SyncError.unknownType(type.identifier) }
            return try SampleWriter.anchor(for: type, in: db)
        }
        var added = 0
        var deleted = 0
        var skipped = 0
        while true {
            try Task.checkCancellation()
            let batch = try await source.changes(for: type, after: anchor, limit: batchSize)
            let points = type.kind == .route ? try await routePoints(for: batch, in: database) : [:]
            let syncedAt = batch.hasMore ? nil : now()
            let result = try await database.writer.write { db in
                var writer = try SampleWriter(db)
                let result = try writer.apply(batch, routePoints: points)
                try SampleWriter.saveAnchor(batch.anchor, syncedAt: syncedAt, for: type, in: db)
                return result
            }
            added += result.added
            deleted += result.deleted
            skipped += result.skipped + batch.skipped
            anchor = batch.anchor
            if !batch.hasMore { break }
        }
        Self.log.info("\(type.identifier, privacy: .public): \(added) new, \(deleted) deleted, \(skipped) skipped")
        return .synced(added: added, deleted: deleted, skipped: skipped)
    }

    private func routePoints(for batch: SampleBatch, in database: HealthDatabase) async throws -> [UUID: [RoutePoint]] {
        let uuids = batch.added.map(\.uuid)
        let stored = try await database.writer.read { db in
            try Set(uuids.filter { try SampleWriter.exists($0, in: db) })
        }
        var points: [UUID: [RoutePoint]] = [:]
        for uuid in uuids where !stored.contains(uuid) {
            points[uuid] = try await source.routePoints(forRoute: uuid)
        }
        return points
    }

    private func linkRoutes(in database: HealthDatabase) async throws -> Int {
        let workouts = try await database.writer.read(SampleWriter.unmatchedRouteWorkouts)
        var linked = 0
        for workout in workouts {
            let routes = try await source.routeUUIDs(forWorkout: workout)
            guard !routes.isEmpty else { continue }
            linked += try await database.writer.write { try SampleWriter.link(routes: routes, toWorkout: workout, in: $0) }
        }
        return linked
    }
}
