import Foundation
import GRDB
import Synchronization
import Testing
@testable import OpenHealth

@Suite("Health sync")
struct SyncEngineTests {
    let database: HealthDatabase
    let source: FakeHealthSource
    let steps = TestTypes.steps
    let heartRate = TestTypes.heartRate
    let bloodPressure = TestTypes.bloodPressure
    let sleep = HealthTypeRegistry.sleep

    init() throws {
        database = try HealthDatabase.inMemory()
        source = FakeHealthSource()
        try TestTypes.seed(database)
    }

    private func engine(_ source: FakeHealthSource? = nil, batchSize: Int = 100) -> SyncEngine {
        SyncEngine(database: database, source: source ?? self.source, types: TestTypes.synced, batchSize: batchSize, now: { Fake.date(12) })
    }

    private func count(_ table: String, _ condition: String = "1") throws -> Int {
        try database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM \(table) WHERE \(condition)")! }
    }

    private func stored(_ uuid: UUID) throws -> Bool {
        try database.writer.read { try SampleWriter.exists(uuid, in: $0) }
    }

    @Test func storesEveryKind() async throws {
        let route = UUID()
        source.add(
            Fake.quantity(steps, 1200),
            Fake.quantity(heartRate, 62),
            Fake.sleep(3),
            Fake.bloodPressure(120, 80),
            Fake.workout(),
            Fake.route(uuid: route)
        )
        source.setRoutePoints([
            RoutePoint(time: Fake.date(10), latitude: 52.5, longitude: 13.4, altitude: 34, speed: 3),
            RoutePoint(time: Fake.date(10.5), latitude: 52.6, longitude: 13.5),
            RoutePoint(time: Fake.date(10.5), latitude: 52.7, longitude: 13.6),
        ], for: route)

        let report = await engine().sync()

        #expect(report.failedTypes.isEmpty)
        #expect(report.outcomes.count == TestTypes.synced.count)
        #expect(try count("sample") == 8)
        #expect(try count("quantity_sample") == 4)
        #expect(try count("category_sample", "value = 3") == 1)
        #expect(try count("correlation_member") == 2)
        #expect(try count("source") == 2)
        #expect(try count("workout", "activity_type = 37") == 1)
        #expect(try count("workout_activity") == 2)
        #expect(try count("workout_event", "activity_id IS NULL") == 1)
        #expect(try count("workout_event", "activity_id IS NOT NULL") == 1)
        #expect(try count("workout_statistic", "activity_id IS NULL") == 2)
        #expect(try count("workout_statistic", "activity_id IS NOT NULL") == 1)
        #expect(try count("route_point") == 2)
        #expect(try count("sample_type", "anchor IS NOT NULL AND synced_at IS NOT NULL") == TestTypes.synced.count)
        #expect(try count("sample_type", "identifier = 'HKQuantityTypeIdentifierHeartRate' AND unit = 'count/min'") == 1)
    }

    @Test func syncingAgainAddsOnlyWhatsNew() async throws {
        let engine = engine()
        source.add(Fake.quantity(steps, 100))
        _ = await engine.sync()
        source.add(Fake.quantity(steps, 200))
        let report = await engine.sync()

        #expect(report.outcomes[steps.identifier] == .synced(added: 1, deleted: 0))
        #expect(try count("sample") == 2)
        #expect(source.calls(for: steps).map(\.anchor) == [nil, 1])
    }

    @Test func duplicatesAreIgnored() async throws {
        let sample = Fake.quantity(steps, 100)
        let shared = (UUID(), UUID())
        source.add(sample, sample, Fake.quantity(steps, 50))
        source.add(Fake.bloodPressure(120, 80, halves: shared), Fake.bloodPressure(120, 80, halves: shared))

        let report = await engine(batchSize: 1).sync()

        #expect(report.outcomes[steps.identifier] == .synced(added: 2, deleted: 0))
        #expect(try count("sample", "uuid = '\(sample.uuid.uuidString)'") == 1)
        #expect(try count("quantity_sample", "value = 100") == 1)
        #expect(try count("correlation_member") == 4)
        #expect(try count("sample", "type_id IN (SELECT id FROM sample_type WHERE identifier LIKE '%BloodPressureS%' OR identifier LIKE '%BloodPressureD%')") == 2)
    }

    @Test func freshAnchorAfterLostStateDoesNotDuplicate() async throws {
        source.add(Fake.quantity(steps, 100), Fake.workout())
        _ = await engine().sync()
        try await database.writer.write { try $0.execute(sql: "UPDATE sample_type SET anchor = NULL") }
        let report = await engine().sync()

        #expect(report.outcomes[steps.identifier] == .synced(added: 0, deleted: 0))
        #expect(try count("sample") == 2)
        #expect(try count("workout_activity") == 2)
    }

    @Test func deletionsRemoveSamplesAndTheirDetails() async throws {
        let engine = engine()
        let kept = Fake.quantity(steps, 100)
        let removed = Fake.quantity(steps, 200)
        let sleepSample = Fake.sleep(3)
        source.add(kept, removed, sleepSample)
        _ = await engine.sync()

        source.delete(removed.uuid, type: steps)
        source.delete(sleepSample.uuid, type: sleep)
        source.delete(UUID(), type: steps)
        let report = await engine.sync()

        #expect(report.outcomes[steps.identifier] == .synced(added: 0, deleted: 1))
        #expect(try stored(kept.uuid))
        #expect(try !stored(removed.uuid))
        #expect(try count("quantity_sample") == 1)
        #expect(try count("category_sample") == 0)
    }

    @Test func sampleAddedAndDeletedBetweenSyncsIsNeverStored() async throws {
        let sample = Fake.quantity(steps, 100)
        source.add(sample)
        source.delete(sample.uuid, type: steps)
        _ = await engine().sync()
        #expect(try !stored(sample.uuid))
    }

    @Test func deletingABloodPressureReadingDeletesItsHalves() async throws {
        let engine = engine()
        let reading = Fake.bloodPressure(120, 80)
        source.add(reading, Fake.bloodPressure(130, 85))
        _ = await engine.sync()
        #expect(try count("sample") == 6)

        source.delete(reading.uuid, type: bloodPressure)
        _ = await engine.sync()

        #expect(try count("sample") == 3)
        #expect(try count("correlation_member") == 2)
        #expect(try count("quantity_sample", "value IN (120, 80)") == 0)
    }

    @Test func deletingAWorkoutCascadesAndUnlinksItsRoute() async throws {
        let engine = engine()
        let workout = Fake.workout()
        let route = UUID()
        source.add(workout, Fake.route(uuid: route))
        source.setRoutePoints([RoutePoint(time: Fake.date(10), latitude: 1, longitude: 2)], for: route)
        source.link(routes: [route], toWorkout: workout.uuid)
        _ = await engine.sync()
        #expect(try count("workout_route", "workout_id IS NOT NULL") == 1)

        source.delete(workout.uuid, type: .workout)
        _ = await engine.sync()

        #expect(try count("workout") == 0)
        #expect(try count("workout_activity") == 0)
        #expect(try count("workout_event") == 0)
        #expect(try count("workout_statistic") == 0)
        #expect(try count("workout_route", "workout_id IS NULL") == 1)
        #expect(try count("route_point") == 1)

        source.delete(route, type: .workoutRoute)
        _ = await engine.sync()
        #expect(try count("workout_route") == 0)
        #expect(try count("route_point") == 0)
    }

    @Test func routeThatArrivesBeforeItsWorkoutIsLinkedLater() async throws {
        let engine = engine()
        let route = UUID()
        source.add(Fake.route(uuid: route))
        let first = await engine.sync()
        #expect(first.routesLinked == 0)
        #expect(try count("workout_route", "workout_id IS NULL") == 1)

        let workout = Fake.workout()
        source.add(workout, Fake.workout(start: 15, end: 16))
        source.link(routes: [route], toWorkout: workout.uuid)
        let second = await engine.sync()

        #expect(second.routesLinked == 1)
        let linked = try await database.writer.read {
            try String.fetchOne($0, sql: "SELECT s.uuid FROM workout_route r JOIN sample s ON s.id = r.workout_id")
        }
        #expect(linked == workout.uuid.uuidString)
    }

    @Test func resumesAfterAnInterruptedSync() async throws {
        let samples = (0..<5).map { Fake.quantity(steps, Double($0 + 1) * 100, at: Double(8 + $0)) }
        for sample in samples { source.add(sample) }
        source.fail(steps, .onCall(2))

        let first = await engine(batchSize: 2).sync()
        #expect(first.failedTypes == [steps.identifier])
        #expect(try count("sample") == 2)
        #expect(try count("sample_type", "identifier = '\(steps.identifier)' AND anchor IS NOT NULL AND synced_at IS NULL") == 1)

        let second = await engine(batchSize: 2).sync()
        #expect(second.outcomes[steps.identifier] == .synced(added: 3, deleted: 0))
        #expect(try count("sample") == 5)
        #expect(source.calls(for: steps).map(\.anchor) == [nil, 2, 2, 4])
        #expect(try count("sample_type", "identifier = '\(steps.identifier)' AND synced_at IS NOT NULL") == 1)
    }

    @Test func oneTypeFailingDoesNotStopTheOthers() async throws {
        source.add(Fake.quantity(steps, 100), Fake.quantity(heartRate, 60), Fake.sleep(3))
        source.fail(heartRate, .always)

        let report = await engine().sync()

        #expect(report.failedTypes == [heartRate.identifier])
        #expect(report.outcomes[steps.identifier] == .synced(added: 1, deleted: 0))
        #expect(report.outcomes[sleep.identifier] == .synced(added: 1, deleted: 0))
        #expect(try count("sample") == 2)
        #expect(try count("sample_type", "identifier = '\(heartRate.identifier)' AND anchor IS NULL") == 1)
    }

    @Test func sampleThatCantBeStoredIsSkippedAndTheAnchorMoves() async throws {
        let food = HealthTypeDescriptor.correlation("HKCorrelationTypeIdentifierFood")
        try TestTypes.add([food], to: database)
        let bad = HealthSample(
            uuid: UUID(), typeIdentifier: food.identifier, source: Fake.watch, start: Fake.date(8), end: Fake.date(8),
            body: .correlation([Fake.quantity(.quantity("HKQuantityTypeIdentifierDietaryUnknown", unit: "g"), 1, source: Fake.watch)])
        )
        let good = HealthSample(
            uuid: UUID(), typeIdentifier: food.identifier, source: Fake.watch, start: Fake.date(9), end: Fake.date(9),
            body: .correlation([])
        )
        source.add(bad, good)
        let engine = SyncEngine(database: database, source: source, types: [food])

        let first = await engine.sync()
        #expect(first.outcomes[food.identifier] == .synced(added: 1, deleted: 0, skipped: 1))
        #expect(try !stored(bad.uuid))
        #expect(try stored(good.uuid))
        #expect(try count("source") == 1)

        let later = await engine.sync()
        #expect(later.outcomes[food.identifier] == .synced(added: 0, deleted: 0, skipped: 0))
        #expect(source.calls(for: food).map(\.anchor) == [nil, 2])
    }

    @Test func skippedSamplesFromTheSourceAreCounted() async throws {
        let counting = SkippingSource(skipped: 2)
        let report = await SyncEngine(database: database, source: counting, types: [steps]).sync()
        #expect(report.outcomes[steps.identifier] == .synced(added: 0, deleted: 0, skipped: 2))
    }

    @Test func databaseIsOpenedOnFirstSyncAndRetriedAfterAFailure() async throws {
        let opens = Mutex(0)
        let database = self.database
        let engine = SyncEngine(
            openDatabase: {
                let attempt = opens.withLock { $0 += 1; return $0 }
                if attempt == 1 { throw FakeHealthSource.TestFailure() }
                return database
            },
            source: source,
            types: [steps]
        )
        source.add(Fake.quantity(steps, 100))
        #expect(opens.withLock { $0 } == 0)

        let first = await engine.sync()
        #expect(first.failedTypes == [steps.identifier])
        #expect(source.calls.isEmpty)

        let second = await engine.sync()
        #expect(second.outcomes[steps.identifier] == .synced(added: 1, deleted: 0))
        _ = await engine.sync()
        #expect(opens.withLock { $0 } == 2)
    }

    @Test func typeMissingFromTheDatabaseFailsOnlyItself() async throws {
        let missing = HealthTypeDescriptor.quantity("HKQuantityTypeIdentifierBodyMass", unit: "kg")
        source.add(Fake.quantity(missing, 70), Fake.quantity(steps, 100))
        let report = await SyncEngine(database: database, source: source, types: [missing, steps]).sync()

        #expect(report.outcomes[missing.identifier] == .failed(String(describing: SyncError.unknownType(missing.identifier))))
        #expect(report.outcomes[steps.identifier] == .synced(added: 1, deleted: 0))
        #expect(source.calls(for: missing).isEmpty)
        #expect(try count("sample_type", "identifier = '\(missing.identifier)'") == 0)
    }

    @Test func registryTypesSyncWithTheSeededRows() async throws {
        let database = try HealthDatabase.inMemory()
        let source = FakeHealthSource()
        source.add(
            Fake.quantity(HealthTypeRegistry.restingHeartRate, 58),
            Fake.quantity(HealthTypeRegistry.heartRateVariability, 42),
            Fake.sleep(3)
        )
        let report = await SyncEngine(database: database, source: source).sync()

        #expect(Set(report.outcomes.keys) == Set(HealthTypeRegistry.synced.map(\.identifier)))
        #expect(report.failedTypes.isEmpty)
        let samples = try await database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM sample")! }
        #expect(samples == 3)
    }

    @Test func simultaneousRequestsShareOneRun() async throws {
        let slow = FakeHealthSource(delay: .milliseconds(50))
        slow.add(Fake.quantity(steps, 100))
        let engine = engine(slow)

        async let a = engine.sync()
        async let b = engine.sync()
        async let c = engine.sync()
        let reports = await [a, b, c]

        #expect(reports.allSatisfy { $0 == reports[0] })
        #expect(slow.calls(for: steps).count == 1)
        #expect(try count("sample") == 1)

        _ = await engine.sync()
        #expect(slow.calls(for: steps).count == 2)
    }

    @Test func requestAccessAndSyncSyncs() async throws {
        source.add(Fake.quantity(steps, 100))
        let report = try await engine().requestAccessAndSync()
        #expect(report.outcomes[steps.identifier] == .synced(added: 1, deleted: 0))
    }
}

private final class SkippingSource: HealthSampleSource {
    let skipped: Int
    init(skipped: Int) { self.skipped = skipped }
    func requestReadAccess(to types: [HealthTypeDescriptor]) async throws {}
    func changes(for type: HealthTypeDescriptor, after anchor: Data?, limit: Int) async throws -> SampleBatch {
        SampleBatch(added: [], deleted: [], anchor: Data(), hasMore: false, skipped: skipped)
    }
    func routePoints(forRoute uuid: UUID) async throws -> [RoutePoint] { [] }
    func routeUUIDs(forWorkout uuid: UUID) async throws -> [UUID] { [] }
}

@Suite("HealthKit metadata")
struct MetadataJSONTests {
    @Test func nonFiniteNumbersBecomeStrings() throws {
        let json = try #require(HealthKitSampleSource.json([
            "nan": Double.nan, "infinity": Double.infinity, "value": 1.5, "text": "x",
        ]))
        let object = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        #expect(object["nan"] as? String == "nan")
        #expect(object["infinity"] as? String == "inf")
        #expect(object["value"] as? Double == 1.5)
        #expect(object["text"] as? String == "x")
    }

    @Test func emptyMetadataIsNil() {
        #expect(HealthKitSampleSource.json(nil) == nil)
        #expect(HealthKitSampleSource.json([:]) == nil)
    }
}
