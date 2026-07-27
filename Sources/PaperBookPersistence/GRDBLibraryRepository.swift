import Foundation
import GRDB
import PaperBook

public struct DatabaseSettings: Equatable, Sendable {
    public let journalMode: String
    public let synchronous: Int
    public let foreignKeysEnabled: Bool
    public let busyTimeoutMilliseconds: Int
    public let readerBusyTimeoutMilliseconds: Int
}

public actor GRDBLibraryRepository: LibraryRepository {
    let databasePool: DatabasePool

    public init(databaseURL: URL) throws {
        try FileManager.default.createDirectory(
            at: databaseURL.deletingLastPathComponent(),
            withIntermediateDirectories: true,
        )

        do {
            databasePool = try LibraryDatabase.open(at: databaseURL)
        } catch let error as PaperBookPersistenceError {
            throw error
        } catch {
            throw PaperBookPersistenceError.databaseFailure(String(describing: error))
        }
    }

    public func createSession(
        id: CaptureSessionID = CaptureSessionID(),
        startedAt: Date = Date(),
    ) throws -> CaptureSession {
        let session = CaptureSession(
            id: id,
            state: .active,
            startedAt: startedAt.databasePrecision,
        )

        return try performDatabaseOperation {
            try databasePool.write { database in
                try CaptureSessionRecord(session).insert(database)
                return session
            }
        }
    }

    public func session(id: CaptureSessionID) throws -> CaptureSession? {
        try performDatabaseOperation {
            try databasePool.read { database in
                try CaptureSessionRecord
                    .fetchOne(database, key: id.description)?
                    .model()
            }
        }
    }

    public func pages(sessionID: CaptureSessionID) throws -> [CapturedPage] {
        try performDatabaseOperation {
            try databasePool.read { database in
                try PageRecord
                    .filter(Column("sessionID") == sessionID.description)
                    .order(Column("captureSequence"))
                    .fetchAll(database)
                    .map { try $0.model() }
            }
        }
    }

    public func page(id: PageID) throws -> CapturedPage? {
        try performDatabaseOperation {
            try databasePool.read { database in
                try PageRecord
                    .fetchOne(database, key: id.description)?
                    .model()
            }
        }
    }

    public func artifact(id: ArtifactID) throws -> ArtifactMetadata? {
        try performDatabaseOperation {
            try databasePool.read { database in
                try ArtifactRecord
                    .fetchOne(database, key: id.description)?
                    .model()
            }
        }
    }

    public func summary() throws -> LibrarySummary {
        try performDatabaseOperation {
            try databasePool.read { database in
                try LibrarySummary(
                    sessionCount: CaptureSessionRecord.fetchCount(database),
                    pageCount: PageRecord.fetchCount(database),
                    artifactCount: ArtifactRecord.fetchCount(database),
                    pendingCommitCount: PendingFileCommitRecord.fetchCount(database),
                )
            }
        }
    }

    public func databaseSettings() throws -> DatabaseSettings {
        try performDatabaseOperation {
            let writerSettings = try databasePool.writeWithoutTransaction { database in
                try (
                    journalMode: String.fetchOne(
                        database,
                        sql: "PRAGMA journal_mode",
                    ) ?? "",
                    synchronous: Int.fetchOne(
                        database,
                        sql: "PRAGMA synchronous",
                    ) ?? -1,
                    foreignKeysEnabled: Int.fetchOne(
                        database,
                        sql: "PRAGMA foreign_keys",
                    ) == 1,
                    busyTimeoutMilliseconds: Int.fetchOne(
                        database,
                        sql: "PRAGMA busy_timeout",
                    ) ?? -1,
                )
            }
            let readerBusyTimeoutMilliseconds = try databasePool.read { database in
                try Int.fetchOne(database, sql: "PRAGMA busy_timeout") ?? -1
            }

            return DatabaseSettings(
                journalMode: writerSettings.journalMode,
                synchronous: writerSettings.synchronous,
                foreignKeysEnabled: writerSettings.foreignKeysEnabled,
                busyTimeoutMilliseconds: writerSettings.busyTimeoutMilliseconds,
                readerBusyTimeoutMilliseconds: readerBusyTimeoutMilliseconds,
            )
        }
    }

    public func close() throws {
        try performDatabaseOperation {
            try databasePool.close()
        }
    }

    func reserveOriginalCommit(_ commit: PendingOriginalCommit) throws {
        try performDatabaseOperation {
            try databasePool.write { database in
                guard
                    let session = try CaptureSessionRecord.fetchOne(
                        database,
                        key: commit.sessionID.description,
                    )
                else {
                    throw PaperBookPersistenceError.sessionNotFound
                }

                guard session.state == CaptureSessionState.active.rawValue else {
                    throw PaperBookPersistenceError.sessionNotActive
                }

                let committedSequenceExists = try Bool.fetchOne(
                    database,
                    sql: """
                    SELECT EXISTS(
                        SELECT 1
                        FROM page
                        WHERE sessionID = ? AND captureSequence = ?
                    )
                    """,
                    arguments: [commit.sessionID.description, commit.captureSequence],
                ) ?? false
                let pendingSequenceExists = try Bool.fetchOne(
                    database,
                    sql: """
                    SELECT EXISTS(
                        SELECT 1
                        FROM pendingFileCommit
                        WHERE sessionID = ? AND captureSequence = ?
                    )
                    """,
                    arguments: [commit.sessionID.description, commit.captureSequence],
                ) ?? false

                guard !committedSequenceExists, !pendingSequenceExists else {
                    throw PaperBookPersistenceError.captureSequenceAlreadyUsed(
                        commit.captureSequence,
                    )
                }

                try PendingFileCommitRecord(commit).insert(database)
            }
        }
    }

    func artifacts() throws -> [ArtifactMetadata] {
        try performDatabaseOperation {
            try databasePool.read { database in
                try ArtifactRecord
                    .order(Column("createdAt"), Column("id"))
                    .fetchAll(database)
                    .map { try $0.model() }
            }
        }
    }

    func referencedArtifactPaths() throws -> Set<String> {
        try performDatabaseOperation {
            try databasePool.read { database in
                let artifactPaths = try String.fetchAll(
                    database,
                    sql: "SELECT relativePath FROM artifact",
                )
                let pendingRows = try Row.fetchAll(
                    database,
                    sql: """
                    SELECT stagingRelativePath, finalRelativePath
                    FROM pendingFileCommit
                    """,
                )
                var paths = Set(artifactPaths)

                for row in pendingRows {
                    paths.insert(row["stagingRelativePath"])
                    paths.insert(row["finalRelativePath"])
                }

                return paths
            }
        }
    }

    func markArtifactNeedsReview(id: ArtifactID) throws {
        try performDatabaseOperation {
            try databasePool.write { database in
                try database.execute(
                    sql: """
                    UPDATE artifact
                    SET qualityState = ?
                    WHERE id = ?
                    """,
                    arguments: [
                        ArtifactQualityState.needsReview.rawValue,
                        id.description,
                    ],
                )

                guard database.changesCount == 1 else {
                    throw PaperBookPersistenceError.databaseFailure(
                        "Could not mark artifact \(id) as needing review.",
                    )
                }
            }
        }
    }

    func completeOriginalCommit(
        _ commit: PendingOriginalCommit,
    ) throws -> OriginalCommitResult {
        try performDatabaseOperation {
            try databasePool.write { database in
                guard
                    let record = try PendingFileCommitRecord
                    .filter(Column("commitGroupID") == commit.commitGroupID.description)
                    .filter(Column("artifactID") == commit.artifactID.description)
                    .fetchOne(database)
                else {
                    throw PaperBookPersistenceError.pendingCommitNotFound
                }

                guard case let .original(storedCommit) = try record.model(),
                      storedCommit.matchesReservation(commit)
                else {
                    throw PaperBookPersistenceError.pendingCommitChanged
                }

                try PageRecord(commit.page).insert(database)
                try ArtifactRecord(commit.artifact).insert(database)

                let deleted = try record.delete(database)
                guard deleted else {
                    throw PaperBookPersistenceError.pendingCommitNotFound
                }

                return OriginalCommitResult(
                    page: commit.page,
                    artifact: commit.artifact,
                )
            }
        }
    }

    func cancelPendingOriginalCommit(_ commit: PendingOriginalCommit) throws {
        try performDatabaseOperation {
            try databasePool.write { database in
                guard
                    let record = try PendingFileCommitRecord
                    .filter(Column("commitGroupID") == commit.commitGroupID.description)
                    .filter(Column("artifactID") == commit.artifactID.description)
                    .fetchOne(database)
                else {
                    throw PaperBookPersistenceError.pendingCommitNotFound
                }

                guard case let .original(storedCommit) = try record.model(),
                      storedCommit.matchesReservation(commit)
                else {
                    throw PaperBookPersistenceError.pendingCommitChanged
                }

                guard try record.delete(database) else {
                    throw PaperBookPersistenceError.pendingCommitNotFound
                }
            }
        }
    }

    func performDatabaseOperation<T>(_ operation: () throws -> T) throws -> T {
        do {
            return try operation()
        } catch let error as PaperBookPersistenceError {
            throw error
        } catch {
            throw PaperBookPersistenceError.databaseFailure(String(describing: error))
        }
    }
}
