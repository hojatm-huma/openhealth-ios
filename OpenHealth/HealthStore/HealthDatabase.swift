import Foundation
import GRDB

final class HealthDatabase: Sendable {
    let writer: any DatabaseWriter

    static func open(in folder: URL? = nil) throws -> HealthDatabase {
        let folder = try folder ?? FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("HealthStore", isDirectory: true)
        try prepare(folder: folder)
        let pool = try DatabasePool(path: folder.appendingPathComponent("health.sqlite").path, configuration: configuration)
        return try HealthDatabase(writer: pool)
    }

    static func inMemory() throws -> HealthDatabase {
        try HealthDatabase(writer: DatabaseQueue(configuration: configuration))
    }

    init(writer: any DatabaseWriter) throws {
        self.writer = writer
        try Self.migrator.migrate(writer)
    }

    private static var configuration: Configuration {
        var configuration = Configuration()
        configuration.foreignKeysEnabled = true
        configuration.publicStatementArguments = false
        return configuration
    }

    static func prepare(folder: URL) throws {
        let manager = FileManager.default
        if !manager.fileExists(atPath: folder.path) {
            try manager.createDirectory(
                at: folder,
                withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.complete]
            )
        } else {
            try manager.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: folder.path)
        }
        var folder = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.execute(sql: schemaV1)
        }
        return migrator
    }

    static let schemaV1 = #"""
-- Health database schema (SQLite, on device, single user)
-- Diagram: schema-erd.svg
-- Times are Unix seconds (UTC). Run the PRAGMA on every connection.


-- App and hardware that recorded the data
CREATE TABLE source (
  id           INTEGER PRIMARY KEY,
  bundle_id    TEXT NOT NULL,
  name         TEXT NOT NULL,
  product_type TEXT NOT NULL DEFAULT '',   -- e.g. 'Watch7,1'
  UNIQUE (bundle_id, name, product_type)
);

-- One row per HealthKit type, with its unit and sync position
CREATE TABLE sample_type (
  id         INTEGER PRIMARY KEY,
  identifier TEXT NOT NULL UNIQUE,         -- HealthKit identifier
  kind       TEXT NOT NULL
             CHECK (kind IN ('quantity', 'category', 'correlation', 'workout', 'route')),
  unit       TEXT,                         -- quantity types only
  anchor     BLOB,                         -- archived HKQueryAnchor
  synced_at  REAL,                         -- last successful sync
  verified_at REAL                         -- last full uuid comparison
);

INSERT INTO sample_type (identifier, kind, unit) VALUES
  ('HKCategoryTypeIdentifierSleepAnalysis',            'category', NULL),
  ('HKQuantityTypeIdentifierHeartRateVariabilitySDNN', 'quantity', 'ms'),
  ('HKQuantityTypeIdentifierRestingHeartRate',         'quantity', 'count/min');

-- What every record shares
CREATE TABLE sample (
  id         INTEGER PRIMARY KEY,
  uuid       TEXT NOT NULL UNIQUE,         -- HealthKit uuid
  type_id    INTEGER NOT NULL REFERENCES sample_type (id),
  source_id  INTEGER NOT NULL REFERENCES source (id),
  start_time REAL NOT NULL,
  end_time   REAL NOT NULL,
  time_zone  TEXT,
  metadata   TEXT,                         -- JSON
  CHECK (end_time >= start_time)
);
CREATE INDEX sample_type_time ON sample (type_id, start_time);
CREATE INDEX sample_source ON sample (source_id);

CREATE TABLE quantity_sample (
  sample_id INTEGER PRIMARY KEY REFERENCES sample (id) ON DELETE CASCADE,
  value     REAL NOT NULL,                 -- in sample_type.unit
  count     INTEGER NOT NULL DEFAULT 1,
  minimum   REAL,
  maximum   REAL
);

CREATE TABLE category_sample (
  sample_id INTEGER PRIMARY KEY REFERENCES sample (id) ON DELETE CASCADE,
  value     INTEGER NOT NULL
);

-- Groups samples, e.g. the two halves of a blood pressure reading
CREATE TABLE correlation_member (
  parent_id INTEGER NOT NULL REFERENCES sample (id) ON DELETE CASCADE,
  child_id  INTEGER NOT NULL REFERENCES sample (id) ON DELETE CASCADE,
  PRIMARY KEY (parent_id, child_id)
) WITHOUT ROWID;
CREATE INDEX correlation_member_child ON correlation_member (child_id);

CREATE TABLE workout (
  sample_id     INTEGER PRIMARY KEY REFERENCES sample (id) ON DELETE CASCADE,
  activity_type INTEGER NOT NULL,          -- HKWorkoutActivityType raw value
  duration_s    REAL NOT NULL
);

-- One part of a workout, e.g. the swim in a triathlon
CREATE TABLE workout_activity (
  id            INTEGER PRIMARY KEY,
  uuid          TEXT NOT NULL UNIQUE,
  workout_id    INTEGER NOT NULL REFERENCES workout (sample_id) ON DELETE CASCADE,
  activity_type INTEGER NOT NULL,
  start_time    REAL NOT NULL,
  end_time      REAL,
  duration_s    REAL NOT NULL
);
CREATE INDEX workout_activity_workout ON workout_activity (workout_id);

-- Pauses, laps and segments
CREATE TABLE workout_event (
  id          INTEGER PRIMARY KEY,
  workout_id  INTEGER NOT NULL REFERENCES workout (sample_id) ON DELETE CASCADE,
  activity_id INTEGER REFERENCES workout_activity (id) ON DELETE CASCADE,
  type        INTEGER NOT NULL,            -- HKWorkoutEventType raw value
  start_time  REAL NOT NULL,
  end_time    REAL NOT NULL
);
CREATE INDEX workout_event_workout ON workout_event (workout_id, start_time);
CREATE INDEX workout_event_activity ON workout_event (activity_id);

-- activity_id is NULL for whole-workout statistics
CREATE TABLE workout_statistic (
  id          INTEGER PRIMARY KEY,
  workout_id  INTEGER NOT NULL REFERENCES workout (sample_id) ON DELETE CASCADE,
  activity_id INTEGER REFERENCES workout_activity (id) ON DELETE CASCADE,
  type_id     INTEGER NOT NULL REFERENCES sample_type (id),
  sum         REAL,
  average     REAL,
  minimum     REAL,
  maximum     REAL
);
CREATE UNIQUE INDEX workout_statistic_unique
  ON workout_statistic (workout_id, IFNULL(activity_id, 0), type_id);
CREATE INDEX workout_statistic_activity ON workout_statistic (activity_id);

-- Routes are separate HealthKit samples and can arrive after the workout.
-- workout_id stays NULL until the route is matched to its workout.
CREATE TABLE workout_route (
  sample_id  INTEGER PRIMARY KEY REFERENCES sample (id) ON DELETE CASCADE,
  workout_id INTEGER REFERENCES workout (sample_id) ON DELETE SET NULL
);
CREATE INDEX workout_route_workout ON workout_route (workout_id);

CREATE TABLE route_point (
  route_id  INTEGER NOT NULL REFERENCES workout_route (sample_id) ON DELETE CASCADE,
  time      REAL NOT NULL,
  latitude  REAL NOT NULL,
  longitude REAL NOT NULL,
  altitude  REAL,
  speed     REAL,
  PRIMARY KEY (route_id, time)
) WITHOUT ROWID;
"""#
}
