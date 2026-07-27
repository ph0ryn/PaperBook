import Foundation
import GRDB
import PaperBook
@testable import PaperBookPersistence
import Testing

@Test func `database upgrades a v2 pending original row to generic commit schema`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    try paths.prepareDirectories()
    let databaseQueue = try DatabaseQueue(path: paths.databaseURL.path)
    let sessionUUID = try #require(
        UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"),
    )
    try installCurrentFoundationV1(in: databaseQueue) { database in
        try database.execute(
            sql: """
            INSERT INTO captureSession (id, state, startedAt)
            VALUES ('aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee', 'active', 1000000)
            """,
        )
        let bytes = Data("pending-original".utf8)
        let commit = pendingCommit(
            sessionID: CaptureSessionID(rawValue: sessionUUID),
            captureSequence: 4,
            encodedImage: bytes,
        )
        try database.execute(
            sql: """
            INSERT INTO pendingFileCommit (
                commitGroupID,
                artifactID,
                sessionID,
                pageID,
                captureSequence,
                capturedAt,
                stagingRelativePath,
                finalRelativePath,
                sha256,
                byteCount,
                uniformTypeIdentifier,
                createdAt,
                operation,
                artifactSchemaVersion,
                outputRole
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            arguments: [
                commit.commitGroupID.description,
                commit.artifactID.description,
                commit.sessionID.description,
                commit.pageID.description,
                commit.captureSequence,
                commit.capturedAt,
                commit.stagingRelativePath,
                commit.finalRelativePath,
                commit.sha256,
                commit.byteCount,
                commit.uniformTypeIdentifier,
                commit.createdAt,
                PendingOriginalCommit.operation,
                PendingOriginalCommit.artifactSchemaVersion,
                PendingOriginalCommit.outputRole,
            ],
        )
    }
    try await databaseQueue.write { database in
        try database.execute(
            sql: "DELETE FROM grdb_migrations WHERE identifier = ?",
            arguments: [previousCurrentMigrationIdentifier],
        )
        try database.execute(
            sql: "INSERT INTO grdb_migrations (identifier) VALUES (?)",
            arguments: [currentFoundationMigrationIdentifier],
        )
    }
    try databaseQueue.close()

    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    #expect(try await repository.summary().pendingCommitCount == 1)
    let upgradedQueue = try DatabaseQueue(path: paths.databaseURL.path)
    let upgradedColumns = try await upgradedQueue.read { database in
        try String.fetchAll(
            database,
            sql: "SELECT name FROM pragma_table_info('pendingFileCommit')",
        )
    }
    try upgradedQueue.close()
    #expect(upgradedColumns.contains("artifactKind"))
    #expect(upgradedColumns.contains("qualityState"))
}
