import Foundation
import GRDB
import PaperBook
@testable import PaperBookPersistence
import Testing

// Migration matrices intentionally stay together as one compatibility audit.
// swiftlint:disable file_length
private enum MigrationTestError: Error {
    case migrationUnexpectedlySucceeded
}

private func prepareRollbackDatabase(
    paths: PaperBookLibraryPaths,
    legacyID: String,
) async throws {
    try paths.prepareDirectories()
    let databaseQueue = try DatabaseQueue(path: paths.databaseURL.path)
    try installCurrentFoundationV1(in: databaseQueue)
    try installLegacyFoundation(in: databaseQueue) {
        try insertLegacySession(
            in: $0,
            id: legacyID,
            state: "paused",
            startedAt: 3000.25,
            endedAt: nil,
        )
    }
    try await databaseQueue.write { database in
        try database.execute(
            sql: """
            CREATE TRIGGER fail_legacy_session_copy
            BEFORE INSERT ON captureSession
            BEGIN
                SELECT RAISE(ABORT, 'injected legacy copy failure');
            END
            """,
        )
    }
    try databaseQueue.close()
}

private func readMigrationCounts(
    from databaseQueue: DatabaseQueue,
) async throws -> (current: Int?, legacy: Int?) {
    try await databaseQueue.read { database in
        try (
            current: Int.fetchOne(
                database,
                sql: "SELECT COUNT(*) FROM captureSession",
            ),
            legacy: Int.fetchOne(
                database,
                sql: "SELECT COUNT(*) FROM sessions",
            ),
        )
    }
}

private func consumeRollbackFailure(
    paths: PaperBookLibraryPaths,
) async throws -> (identifiers: [String], counts: (current: Int?, legacy: Int?)) {
    do {
        _ = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
        throw MigrationTestError.migrationUnexpectedlySucceeded
    } catch let error as PaperBookPersistenceError {
        guard case .databaseFailure = error else {
            throw error
        }
    }

    let databaseQueue = try DatabaseQueue(path: paths.databaseURL.path)
    let identifiers = try migrationIdentifiers(in: databaseQueue)
    let counts = try await readMigrationCounts(from: databaseQueue)
    try await databaseQueue.write {
        try $0.execute(sql: "DROP TRIGGER fail_legacy_session_copy")
    }
    try databaseQueue.close()
    return (identifiers, counts)
}

@Test func `database rejects migration identifiers from a newer schema`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    try await repository.close()
    let databaseQueue = try DatabaseQueue(path: paths.databaseURL.path)
    try await databaseQueue.write { database in
        try database.execute(
            sql: """
            INSERT INTO grdb_migrations (identifier)
            VALUES ('v2_from_newer_application')
            """,
        )
    }
    try databaseQueue.close()

    do {
        _ = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
        Issue.record("A database with a newer migration unexpectedly opened.")
    } catch let error as PaperBookPersistenceError {
        #expect(error == .databaseSchemaTooNew)
    }
}

@Test func `database migrates a legacy session from a hybrid schema without loss`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    let legacyID = "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"
    let startedAt = 1_700_000_000.125
    let endedAt = 1_700_000_123.875
    try paths.prepareDirectories()
    var databaseQueue: DatabaseQueue? = try DatabaseQueue(
        path: paths.databaseURL.path,
    )
    try installCurrentFoundationV1(
        in: #require(databaseQueue),
    )
    try installLegacyFoundation(
        in: #require(databaseQueue),
    ) {
        try insertLegacySession(
            in: $0,
            id: legacyID,
            state: "ended",
            startedAt: startedAt,
            endedAt: endedAt,
        )
    }
    try databaseQueue?.close()
    databaseQueue = nil

    let repository = try GRDBLibraryRepository(
        databaseURL: paths.databaseURL,
    )
    let sessionID = try CaptureSessionID(
        rawValue: #require(UUID(uuidString: legacyID)),
    )
    let migratedSession = try await repository.session(id: sessionID)
    let summary = try await repository.summary()
    try await repository.close()

    databaseQueue = try DatabaseQueue(path: paths.databaseURL.path)
    let identifiers = try migrationIdentifiers(
        in: #require(databaseQueue),
    )
    let rawMetadata = try databaseQueue?.read { database in
        try Row.fetchOne(
            database,
            sql: """
            SELECT id, state, startedAt, pausedAt, endedAt
            FROM captureSession
            """,
        )
    }
    let legacyMetadata = try databaseQueue?.read { database in
        try Row.fetchOne(
            database,
            sql: """
            SELECT id, state, started_at, ended_at
            FROM sessions
            """,
        )
    }
    let tablePresence = try await databaseQueue?.read { database in
        try (
            current: database.tableExists("captureSession"),
            legacy: database.tableExists("sessions"),
        )
    }

    #expect(migratedSession?.id == sessionID)
    #expect(migratedSession?.state == .ended)
    #expect(migratedSession?.startedAt == Date(timeIntervalSince1970: startedAt))
    #expect(migratedSession?.pausedAt == nil)
    #expect(migratedSession?.endedAt == Date(timeIntervalSince1970: endedAt))
    #expect(summary.sessionCount == 1)
    #expect(
        identifiers
            == [currentFoundationMigrationIdentifier, derivedArtifactMigrationIdentifier],
    )
    #expect(rawMetadata?["id"] as String? == legacyID.lowercased())
    #expect(rawMetadata?["state"] as String? == "ended")
    #expect(rawMetadata?["startedAt"] as Double? == startedAt * 1000)
    #expect(rawMetadata?["pausedAt"] as Double? == nil)
    #expect(rawMetadata?["endedAt"] as Double? == endedAt * 1000)
    #expect(legacyMetadata?["id"] as String? == legacyID)
    #expect(legacyMetadata?["state"] as String? == "ended")
    #expect(legacyMetadata?["started_at"] as Double? == startedAt)
    #expect(legacyMetadata?["ended_at"] as Double? == endedAt)
    #expect(tablePresence?.current == true)
    #expect(tablePresence?.legacy == true)
}

@Test func `database migrates a legacy session from a legacy-only schema`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    let legacyID = "11111111-2222-3333-4444-555555555555"
    try paths.prepareDirectories()
    var databaseQueue: DatabaseQueue? = try DatabaseQueue(
        path: paths.databaseURL.path,
    )
    try installLegacyFoundation(
        in: #require(databaseQueue),
    ) {
        try insertLegacySession(
            in: $0,
            id: legacyID,
            state: "active",
            startedAt: 1234.5,
            endedAt: nil,
        )
    }
    try databaseQueue?.close()
    databaseQueue = nil

    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    let sessionID = try CaptureSessionID(
        rawValue: #require(UUID(uuidString: legacyID)),
    )
    let migratedSession = try await repository.session(id: sessionID)
    let summary = try await repository.summary()
    try await repository.close()

    databaseQueue = try DatabaseQueue(path: paths.databaseURL.path)
    let identifiers = try migrationIdentifiers(
        in: #require(databaseQueue),
    )
    let tablePresence = try await databaseQueue?.read { database in
        try (
            current: database.tableExists("captureSession"),
            legacy: database.tableExists("sessions"),
        )
    }
    let legacySessionCount = try await databaseQueue?.read {
        try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM sessions")
    }

    #expect(migratedSession?.id == sessionID)
    #expect(migratedSession?.state == .active)
    #expect(migratedSession?.startedAt == Date(timeIntervalSince1970: 1234.5))
    #expect(migratedSession?.endedAt == nil)
    #expect(summary.sessionCount == 1)
    #expect(
        identifiers
            == [currentFoundationMigrationIdentifier, derivedArtifactMigrationIdentifier],
    )
    #expect(tablePresence?.current == true)
    #expect(tablePresence?.legacy == true)
    #expect(legacySessionCount == 1)
}

@Test func `database rejects legacy page data without mutation`() throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    try paths.prepareDirectories()
    var databaseQueue: DatabaseQueue? = try DatabaseQueue(
        path: paths.databaseURL.path,
    )
    try installLegacyFoundation(
        in: #require(databaseQueue),
    ) { database in
        try insertLegacySession(
            in: database,
            id: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE",
            state: "active",
            startedAt: 1000,
            endedAt: nil,
        )
        try database.execute(
            sql: """
            INSERT INTO pages (
                id,
                session_id,
                capture_sequence,
                created_at
            )
            VALUES (
                'legacy-page',
                'AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE',
                1,
                1001
            )
            """,
        )
    }
    let schemaBefore = try databaseQueue?.read {
        try String.fetchAll(
            $0,
            sql: """
            SELECT sql
            FROM sqlite_schema
            WHERE sql IS NOT NULL
            ORDER BY type, name
            """,
        )
    }
    try databaseQueue?.close()
    databaseQueue = nil

    do {
        _ = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
        Issue.record("A database with legacy page data unexpectedly opened.")
    } catch let error as PaperBookPersistenceError {
        #expect(error == .legacyDatabaseContainsData(["pages"]))
    }

    databaseQueue = try DatabaseQueue(path: paths.databaseURL.path)
    let identifiers = try migrationIdentifiers(
        in: #require(databaseQueue),
    )
    let sessionCount = try databaseQueue?.read {
        try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM sessions")
    }
    let pageCount = try databaseQueue?.read {
        try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM pages")
    }
    let currentTableExists = try databaseQueue?.read {
        try $0.tableExists("captureSession")
    }
    let schemaAfter = try databaseQueue?.read {
        try String.fetchAll(
            $0,
            sql: """
            SELECT sql
            FROM sqlite_schema
            WHERE sql IS NOT NULL
            ORDER BY type, name
            """,
        )
    }

    #expect(identifiers == [legacyFoundationMigrationIdentifier])
    #expect(sessionCount == 1)
    #expect(pageCount == 1)
    #expect(currentTableExists == false)
    #expect(schemaAfter == schemaBefore)
}

@Test func `database rejects current data beside a legacy session without mutation`() throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    try paths.prepareDirectories()
    var databaseQueue: DatabaseQueue? = try DatabaseQueue(
        path: paths.databaseURL.path,
    )
    try installCurrentFoundationV1(
        in: #require(databaseQueue),
    ) { database in
        try database.execute(
            sql: """
            INSERT INTO captureSession (
                id,
                state,
                startedAt
            )
            VALUES (
                'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
                'active',
                1000000
            )
            """,
        )
    }
    try installLegacyFoundation(
        in: #require(databaseQueue),
    ) {
        try insertLegacySession(
            in: $0,
            id: "11111111-2222-3333-4444-555555555555",
            state: "active",
            startedAt: 2000,
            endedAt: nil,
        )
    }
    try databaseQueue?.close()
    databaseQueue = nil

    do {
        _ = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
        Issue.record("A hybrid database with current data unexpectedly opened.")
    } catch let error as PaperBookPersistenceError {
        #expect(
            error
                == .legacyDatabaseCurrentSchemaContainsData(
                    ["captureSession"],
                ),
        )
    }

    databaseQueue = try DatabaseQueue(path: paths.databaseURL.path)
    let identifiers = try migrationIdentifiers(
        in: #require(databaseQueue),
    )
    let rowCounts = try databaseQueue?.read { database in
        try (
            current: Int.fetchOne(
                database,
                sql: "SELECT COUNT(*) FROM captureSession",
            ),
            legacy: Int.fetchOne(
                database,
                sql: "SELECT COUNT(*) FROM sessions",
            ),
        )
    }

    #expect(
        identifiers
            == [
                legacyFoundationMigrationIdentifier,
                previousCurrentMigrationIdentifier,
            ],
    )
    #expect(rowCounts?.current == 1)
    #expect(rowCounts?.legacy == 1)
}

@Test func `database rolls back legacy session copy and retries atomically`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    let legacyID = "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"
    try await prepareRollbackDatabase(paths: paths, legacyID: legacyID)
    let failureState = try await consumeRollbackFailure(paths: paths)

    #expect(
        failureState.identifiers
            == [
                legacyFoundationMigrationIdentifier,
                previousCurrentMigrationIdentifier,
            ],
    )
    #expect(failureState.counts.current == 0)
    #expect(failureState.counts.legacy == 1)

    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    let sessionID = try CaptureSessionID(
        rawValue: #require(UUID(uuidString: legacyID)),
    )
    let migratedSession = try await repository.session(id: sessionID)
    try await repository.close()

    let databaseQueue = try DatabaseQueue(path: paths.databaseURL.path)
    let identifiersAfterRetry = try migrationIdentifiers(in: databaseQueue)
    let rowCountsAfterRetry = try await readMigrationCounts(from: databaseQueue)
    try databaseQueue.close()

    #expect(migratedSession?.id == sessionID)
    #expect(migratedSession?.state == .paused)
    #expect(
        migratedSession?.startedAt
            == Date(timeIntervalSince1970: 3000.25),
    )
    #expect(
        identifiersAfterRetry
            == [currentFoundationMigrationIdentifier, derivedArtifactMigrationIdentifier],
    )
    #expect(rowCountsAfterRetry.current == 1)
    #expect(rowCountsAfterRetry.legacy == 1)
}

@Test func `database migrates multiple legacy sessions without loss`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    try paths.prepareDirectories()
    var databaseQueue: DatabaseQueue? = try DatabaseQueue(
        path: paths.databaseURL.path,
    )
    try installLegacyFoundation(
        in: #require(databaseQueue),
    ) { database in
        try insertLegacySession(
            in: database,
            id: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE",
            state: "active",
            startedAt: 1000,
            endedAt: nil,
        )
        try insertLegacySession(
            in: database,
            id: "11111111-2222-3333-4444-555555555555",
            state: "ended",
            startedAt: 2000,
            endedAt: 3000,
        )
    }
    try databaseQueue?.close()
    databaseQueue = nil

    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    let firstID = try CaptureSessionID(
        rawValue: #require(UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")),
    )
    let secondID = try CaptureSessionID(
        rawValue: #require(UUID(uuidString: "11111111-2222-3333-4444-555555555555")),
    )
    let firstSession = try await repository.session(id: firstID)
    let secondSession = try await repository.session(id: secondID)
    let summary = try await repository.summary()
    try await repository.close()

    databaseQueue = try DatabaseQueue(path: paths.databaseURL.path)
    let identifiers = try migrationIdentifiers(
        in: #require(databaseQueue),
    )
    let legacySessionCount = try await databaseQueue?.read {
        try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM sessions")
    }
    let currentTableExists = try await databaseQueue?.read {
        try $0.tableExists("captureSession")
    }
    let currentSessionCount = try await databaseQueue?.read {
        try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM captureSession")
    }

    #expect(firstSession?.id == firstID)
    #expect(firstSession?.state == .active)
    #expect(firstSession?.startedAt == Date(timeIntervalSince1970: 1000))
    #expect(secondSession?.id == secondID)
    #expect(secondSession?.state == .ended)
    #expect(secondSession?.startedAt == Date(timeIntervalSince1970: 2000))
    #expect(secondSession?.endedAt == Date(timeIntervalSince1970: 3000))
    #expect(summary.sessionCount == 2)
    #expect(
        identifiers
            == [currentFoundationMigrationIdentifier, derivedArtifactMigrationIdentifier],
    )
    #expect(legacySessionCount == 2)
    #expect(currentTableExists == true)
    #expect(currentSessionCount == 2)
}

@Test func `database preserves current data beside an empty legacy schema`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    let sessionID = try CaptureSessionID(
        rawValue: #require(UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")),
    )
    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    let session = try await repository.createSession(
        id: sessionID,
        startedAt: Date(timeIntervalSince1970: 1000),
    )
    try await repository.close()

    var databaseQueue: DatabaseQueue? = try DatabaseQueue(
        path: paths.databaseURL.path,
    )
    try installLegacyFoundation(in: #require(databaseQueue))
    try databaseQueue?.close()
    databaseQueue = nil

    let reopenedRepository = try GRDBLibraryRepository(
        databaseURL: paths.databaseURL,
    )
    let reopenedSession = try await reopenedRepository.session(id: sessionID)
    let summary = try await reopenedRepository.summary()
    try await reopenedRepository.close()

    databaseQueue = try DatabaseQueue(path: paths.databaseURL.path)
    let identifiers = try migrationIdentifiers(
        in: #require(databaseQueue),
    )
    let tablePresence = try await databaseQueue?.read { database in
        try (
            current: database.tableExists("captureSession"),
            legacy: database.tableExists("sessions"),
        )
    }
    let legacySessionCount = try await databaseQueue?.read {
        try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM sessions")
    }
    let currentSessionCount = try await databaseQueue?.read {
        try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM captureSession")
    }

    #expect(reopenedSession == session)
    #expect(summary.sessionCount == 1)
    #expect(
        identifiers
            == [currentFoundationMigrationIdentifier, derivedArtifactMigrationIdentifier],
    )
    #expect(tablePresence?.current == true)
    #expect(tablePresence?.legacy == true)
    #expect(legacySessionCount == 0)
    #expect(currentSessionCount == 1)
}

@Test func `database rejects legacy UUID collisions without migration`() throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    try paths.prepareDirectories()
    var databaseQueue: DatabaseQueue? = try DatabaseQueue(
        path: paths.databaseURL.path,
    )
    try installLegacyFoundation(
        in: #require(databaseQueue),
    ) { database in
        try insertLegacySession(
            in: database,
            id: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE",
            state: "active",
            startedAt: 1000,
            endedAt: nil,
        )
        try insertLegacySession(
            in: database,
            id: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
            state: "ended",
            startedAt: 2000,
            endedAt: 3000,
        )
    }
    try databaseQueue?.close()
    databaseQueue = nil

    do {
        _ = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
        Issue.record("A legacy UUID collision unexpectedly migrated.")
    } catch let error as PaperBookPersistenceError {
        #expect(
            error
                == .legacyDatabaseSessionInvalid(
                    "Legacy session identifiers collide after UUID normalization.",
                ),
        )
    }

    databaseQueue = try DatabaseQueue(path: paths.databaseURL.path)
    let identifiers = try migrationIdentifiers(
        in: #require(databaseQueue),
    )
    let currentTableExists = try databaseQueue?.read {
        try $0.tableExists("captureSession")
    }
    let legacySessionCount = try databaseQueue?.read {
        try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM sessions")
    }

    #expect(identifiers == [legacyFoundationMigrationIdentifier])
    #expect(currentTableExists == false)
    #expect(legacySessionCount == 2)
}

@Test func `database floors migrated timestamps to milliseconds`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    try paths.prepareDirectories()
    var databaseQueue: DatabaseQueue? = try DatabaseQueue(
        path: paths.databaseURL.path,
    )
    let sessionID = "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"
    try installLegacyFoundation(
        in: #require(databaseQueue),
    ) {
        try insertLegacySession(
            in: $0,
            id: sessionID,
            state: "ended",
            startedAt: 1000.1239,
            endedAt: 2000.9999,
        )
    }
    try databaseQueue?.close()
    databaseQueue = nil

    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    let identifier = try CaptureSessionID(
        rawValue: #require(UUID(uuidString: sessionID)),
    )
    let session = try await repository.session(id: identifier)
    try await repository.close()

    databaseQueue = try DatabaseQueue(path: paths.databaseURL.path)
    let rawTimestamps = try await databaseQueue?.read { database in
        try (
            startedAt: Int64.fetchOne(
                database,
                sql: "SELECT startedAt FROM captureSession",
            ),
            endedAt: Int64.fetchOne(
                database,
                sql: "SELECT endedAt FROM captureSession",
            ),
        )
    }

    #expect(session?.startedAt == Date(timeIntervalSince1970: 1000.123))
    #expect(session?.endedAt == Date(timeIntervalSince1970: 2000.999))
    #expect(rawTimestamps?.startedAt == 1_000_123)
    #expect(rawTimestamps?.endedAt == 2_000_999)
}

@Test func `database rejects negative legacy timestamps without migration`() throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    try paths.prepareDirectories()
    var databaseQueue: DatabaseQueue? = try DatabaseQueue(
        path: paths.databaseURL.path,
    )
    try installLegacyFoundation(
        in: #require(databaseQueue),
    ) {
        try insertLegacySession(
            in: $0,
            id: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE",
            state: "active",
            startedAt: -1,
            endedAt: nil,
        )
    }
    try databaseQueue?.close()
    databaseQueue = nil

    do {
        _ = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
        Issue.record("A negative legacy timestamp unexpectedly migrated.")
    } catch let error as PaperBookPersistenceError {
        #expect(
            error
                == .legacyDatabaseSessionInvalid(
                    "Legacy started_at must be a finite, non-negative timestamp.",
                ),
        )
    }
}

@Test func `database rejects nonfinite legacy timestamps without migration`() throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    try paths.prepareDirectories()
    var databaseQueue: DatabaseQueue? = try DatabaseQueue(
        path: paths.databaseURL.path,
    )
    try installLegacyFoundation(in: #require(databaseQueue))
    try databaseQueue?.write { database in
        try database.execute(
            sql: """
            INSERT INTO sessions (id, state, started_at, ended_at)
            VALUES ('AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE', 'active', 1e999, NULL)
            """,
        )
    }
    try databaseQueue?.close()
    databaseQueue = nil

    do {
        _ = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
        Issue.record("A nonfinite legacy timestamp unexpectedly migrated.")
    } catch let error as PaperBookPersistenceError {
        #expect(
            error
                == .legacyDatabaseSessionInvalid(
                    "Legacy started_at must be a finite, non-negative timestamp.",
                ),
        )
    }
}

@Test func `database rejects legacy data after a current migration marker`() throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    try paths.prepareDirectories()
    var databaseQueue: DatabaseQueue? = try DatabaseQueue(
        path: paths.databaseURL.path,
    )
    try installCurrentFoundationV1(in: #require(databaseQueue))
    try installLegacyFoundation(
        in: #require(databaseQueue),
    ) {
        try insertLegacySession(
            in: $0,
            id: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE",
            state: "active",
            startedAt: 1000,
            endedAt: nil,
        )
    }
    try databaseQueue?.write { database in
        try database.execute(
            sql: "INSERT INTO grdb_migrations (identifier) VALUES (?)",
            arguments: [currentFoundationMigrationIdentifier],
        )
    }
    try databaseQueue?.close()
    databaseQueue = nil

    do {
        _ = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
        Issue.record("Legacy data after a current migration marker unexpectedly opened.")
    } catch let error as PaperBookPersistenceError {
        #expect(
            error
                == .legacyDatabaseCurrentSchemaMismatch(
                    [
                        "legacy data remains after \(currentFoundationMigrationIdentifier): sessions",
                    ],
                ),
        )
    }

    databaseQueue = try DatabaseQueue(path: paths.databaseURL.path)
    let identifiers = try migrationIdentifiers(
        in: #require(databaseQueue),
    )
    let currentSessionCount = try databaseQueue?.read {
        try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM captureSession")
    }
    let legacySessionCount = try databaseQueue?.read {
        try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM sessions")
    }

    #expect(
        identifiers
            == [
                legacyFoundationMigrationIdentifier,
                previousCurrentMigrationIdentifier,
                currentFoundationMigrationIdentifier,
            ],
    )
    #expect(currentSessionCount == 0)
    #expect(legacySessionCount == 1)
}

@Test func `database upgrades the current v1 marker without changing data`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    let sessionID = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
    try paths.prepareDirectories()
    var databaseQueue: DatabaseQueue? = try DatabaseQueue(
        path: paths.databaseURL.path,
    )
    try installCurrentFoundationV1(
        in: #require(databaseQueue),
    ) { database in
        try database.execute(
            sql: """
            INSERT INTO captureSession (
                id,
                state,
                startedAt,
                endedAt
            )
            VALUES (?, 'ended', 1000250, 2000750)
            """,
            arguments: [sessionID],
        )
    }
    try databaseQueue?.close()
    databaseQueue = nil

    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    let identifier = try CaptureSessionID(
        rawValue: #require(UUID(uuidString: sessionID)),
    )
    let session = try await repository.session(id: identifier)
    try await repository.close()

    databaseQueue = try DatabaseQueue(path: paths.databaseURL.path)
    let identifiers = try migrationIdentifiers(
        in: #require(databaseQueue),
    )

    #expect(session?.id == identifier)
    #expect(session?.state == .ended)
    #expect(session?.startedAt == Date(timeIntervalSince1970: 1000.25))
    #expect(session?.endedAt == Date(timeIntervalSince1970: 2000.75))
    #expect(
        identifiers
            == [currentFoundationMigrationIdentifier, derivedArtifactMigrationIdentifier],
    )
}

@Test func `database retains an empty legacy schema after migration`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    try paths.prepareDirectories()
    var databaseQueue: DatabaseQueue? = try DatabaseQueue(
        path: paths.databaseURL.path,
    )
    try installLegacyFoundation(in: #require(databaseQueue))
    try databaseQueue?.close()
    databaseQueue = nil

    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    let summary = try await repository.summary()
    try await repository.close()

    databaseQueue = try DatabaseQueue(path: paths.databaseURL.path)
    let identifiers = try migrationIdentifiers(
        in: #require(databaseQueue),
    )
    let tablePresence = try await databaseQueue?.read { database in
        try (
            current: database.tableExists("captureSession"),
            legacy: database.tableExists("sessions"),
        )
    }

    #expect(summary.sessionCount == 0)
    #expect(
        identifiers
            == [currentFoundationMigrationIdentifier, derivedArtifactMigrationIdentifier],
    )
    #expect(tablePresence?.current == true)
    #expect(tablePresence?.legacy == true)
}

@Test func `database rejects an incomplete legacy schema without migration`() throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    try paths.prepareDirectories()
    var databaseQueue: DatabaseQueue? = try DatabaseQueue(
        path: paths.databaseURL.path,
    )
    try databaseQueue?.write { database in
        try database.execute(
            sql: """
            CREATE TABLE grdb_migrations (
                identifier TEXT NOT NULL PRIMARY KEY
            );
            INSERT INTO grdb_migrations (identifier)
            VALUES ('foundation-v1');
            """,
        )
    }
    try databaseQueue?.close()
    databaseQueue = nil

    do {
        _ = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
        Issue.record("An incomplete legacy database unexpectedly opened.")
    } catch let error as PaperBookPersistenceError {
        #expect(
            error
                == .legacyDatabaseSchemaIncomplete(
                    [
                        "sessions",
                        "pages",
                        "artifacts",
                        "artifact_inputs",
                        "pipeline_runs",
                        "jobs",
                        "job_attempts",
                        "pending_file_commits",
                    ],
                ),
        )
    }

    databaseQueue = try DatabaseQueue(path: paths.databaseURL.path)
    let identifiers = try migrationIdentifiers(
        in: #require(databaseQueue),
    )
    let currentTableExists = try databaseQueue?.read {
        try $0.tableExists("captureSession")
    }

    #expect(identifiers == [legacyFoundationMigrationIdentifier])
    #expect(currentTableExists == false)
}
