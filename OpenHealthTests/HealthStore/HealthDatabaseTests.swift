import Foundation
import GRDB
import Testing
@testable import OpenHealth

@Suite("Health database")
struct HealthDatabaseTests {
    private func schema(_ db: Database) throws -> [Row] {
        try Row.fetchAll(db, sql: """
            SELECT type, name, tbl_name, sql FROM sqlite_master
            WHERE name NOT LIKE 'sqlite_%' AND name != 'grdb_migrations'
            ORDER BY name
            """)
    }

    @Test func migrationMatchesSchemaDocument() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/database/schema.sql")
        let document = try String(contentsOf: url, encoding: .utf8)
        let reference = try DatabaseQueue()
        try reference.writeWithoutTransaction { try $0.execute(sql: document) }

        let database = try HealthDatabase.inMemory()
        let migrated = try database.writer.read(schema)
        let expected = try reference.read(schema)
        #expect(migrated == expected)
        let seeded = "SELECT * FROM sample_type ORDER BY id"
        #expect(try database.writer.read { try Row.fetchAll($0, sql: seeded) } == reference.read { try Row.fetchAll($0, sql: seeded) })
        #expect(migrated.filter { $0["type"] == "table" }.count == 12)
    }

    @Test func migrationSeedsTheRegistryTypes() throws {
        let database = try HealthDatabase.inMemory()
        let rows = try database.writer.read {
            try Row.fetchAll($0, sql: "SELECT identifier, kind, unit, anchor, synced_at, verified_at FROM sample_type ORDER BY identifier")
        }
        let registry = HealthTypeRegistry.synced.sorted { $0.identifier < $1.identifier }
        #expect(rows.map { $0["identifier"] as String } == registry.map(\.identifier))
        #expect(rows.map { $0["kind"] as String } == registry.map(\.kind.rawValue))
        #expect(rows.map { $0["unit"] as String? } == registry.map(\.unit))
        #expect(rows.allSatisfy { $0["anchor"] == nil && $0["synced_at"] == nil && $0["verified_at"] == nil })
    }

    @Test func foreignKeysAreOnForEveryConnection() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let database = try HealthDatabase.open(in: folder)
        #expect(try database.writer.read { try Bool.fetchOne($0, sql: "PRAGMA foreign_keys") } == true)
        #expect(try database.writer.write { try Bool.fetchOne($0, sql: "PRAGMA foreign_keys") } == true)
        #expect(throws: DatabaseError.self) {
            try database.writer.write { db in
                try db.execute(sql: """
                    INSERT INTO sample (uuid, type_id, source_id, start_time, end_time)
                    VALUES ('x', 99, 99, 0, 0)
                    """)
            }
        }
    }

    @Test func folderIsExcludedFromBackupAndProtected() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = try HealthDatabase.open(in: folder)
        let values = try folder.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("health.sqlite").path))
    }

    @Test func cascades() throws {
        let database = try HealthDatabase.inMemory()
        try database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO source (id, bundle_id, name) VALUES (1, 'com.apple.health', 'Watch');
                INSERT INTO sample_type (id, identifier, kind) VALUES (11, 'workout', 'workout'), (12, 'route', 'route'),
                    (13, 'bp', 'correlation'), (14, 'sys', 'quantity'), (15, 'energy', 'quantity');
                INSERT INTO sample (id, uuid, type_id, source_id, start_time, end_time) VALUES
                    (1, 'w', 11, 1, 0, 10), (2, 'r', 12, 1, 0, 10), (3, 'bp', 13, 1, 0, 0), (4, 'sys', 14, 1, 0, 0);
                INSERT INTO workout VALUES (1, 37, 10);
                INSERT INTO workout_activity (id, uuid, workout_id, activity_type, start_time, duration_s)
                    VALUES (1, 'a', 1, 37, 0, 10);
                INSERT INTO workout_event (workout_id, activity_id, type, start_time, end_time) VALUES (1, 1, 1, 2, 3), (1, NULL, 3, 4, 4);
                INSERT INTO workout_statistic (workout_id, activity_id, type_id, sum) VALUES (1, NULL, 15, 100), (1, 1, 15, 100);
                INSERT INTO workout_route VALUES (2, 1);
                INSERT INTO route_point (route_id, time, latitude, longitude) VALUES (2, 1, 0, 0), (2, 2, 0, 0);
                INSERT INTO quantity_sample (sample_id, value) VALUES (4, 120);
                INSERT INTO correlation_member VALUES (3, 4);
                """)
        }
        func count(_ table: String) throws -> Int {
            try database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM \(table)")! }
        }

        try database.writer.write { try $0.execute(sql: "DELETE FROM sample WHERE uuid = 'w'") }
        #expect(try count("workout") == 0)
        #expect(try count("workout_activity") == 0)
        #expect(try count("workout_event") == 0)
        #expect(try count("workout_statistic") == 0)
        #expect(try count("workout_route") == 1)
        #expect(try database.writer.read { try Int.fetchOne($0, sql: "SELECT workout_id FROM workout_route") } == nil)
        #expect(try count("route_point") == 2)

        try database.writer.write { try $0.execute(sql: "DELETE FROM sample WHERE uuid = 'r'") }
        #expect(try count("workout_route") == 0)
        #expect(try count("route_point") == 0)

        try database.writer.write { try $0.execute(sql: "DELETE FROM sample WHERE uuid = 'bp'") }
        #expect(try count("correlation_member") == 0)
        #expect(try count("quantity_sample") == 1)
    }

    @Test func workoutStatisticIsUniquePerActivityIncludingWhole() throws {
        let database = try HealthDatabase.inMemory()
        #expect(throws: DatabaseError.self) {
            try database.writer.write { db in
                try db.execute(sql: """
                    INSERT INTO source (id, bundle_id, name) VALUES (1, 'b', 'n');
                    INSERT INTO sample_type (id, identifier, kind) VALUES (11, 'workout', 'workout'), (12, 'e', 'quantity');
                    INSERT INTO sample (id, uuid, type_id, source_id, start_time, end_time) VALUES (1, 'w', 11, 1, 0, 1);
                    INSERT INTO workout VALUES (1, 37, 1);
                    INSERT INTO workout_statistic (workout_id, activity_id, type_id) VALUES (1, NULL, 12), (1, NULL, 12);
                    """)
            }
        }
    }
}
