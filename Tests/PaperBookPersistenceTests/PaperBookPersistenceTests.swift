import Foundation
import GRDB
import PaperBook
@testable import PaperBookPersistence
import Testing

@Test func `database bootstraps with required settings and reopens`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    let sessionID = try CaptureSessionID(
        rawValue: #require(UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")),
    )
    let startedAt = Date(timeIntervalSince1970: 1000)
    var repository: GRDBLibraryRepository? = try GRDBLibraryRepository(
        databaseURL: paths.databaseURL,
    )
    let settings = try await repository?.databaseSettings()

    #expect(settings?.journalMode == "wal")
    #expect(settings?.synchronous == 2)
    #expect(settings?.foreignKeysEnabled == true)
    #expect(settings?.busyTimeoutMilliseconds == 5000)
    #expect(settings?.readerBusyTimeoutMilliseconds == 5000)

    let createdSession = try await repository?.createSession(
        id: sessionID,
        startedAt: startedAt,
    )
    #expect(createdSession?.id == sessionID)
    try await repository?.close()
    repository = nil

    let reopenedRepository = try GRDBLibraryRepository(
        databaseURL: paths.databaseURL,
    )
    let reopenedSession = try await reopenedRepository.session(id: sessionID)
    let summary = try await reopenedRepository.summary()

    #expect(reopenedSession == createdSession)
    #expect(summary.sessionCount == 1)
    #expect(summary.pageCount == 0)
    #expect(summary.artifactCount == 0)
    #expect(summary.pendingCommitCount == 0)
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

@Test func `database accepts an empty legacy schema beside the current schema`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    let currentSession = try await repository.createSession(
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
    let reopenedSession = try await reopenedRepository.session(
        id: currentSession.id,
    )
    let summary = try await reopenedRepository.summary()
    try await reopenedRepository.close()

    databaseQueue = try DatabaseQueue(path: paths.databaseURL.path)
    let identifiers = try migrationIdentifiers(
        in: #require(databaseQueue),
    )
    let legacyTableStillExists = try await databaseQueue?.read {
        try $0.tableExists("sessions")
    }

    #expect(reopenedSession == currentSession)
    #expect(summary.sessionCount == 1)
    #expect(identifiers == [currentFoundationMigrationIdentifier])
    #expect(legacyTableStillExists == true)
}

@Test func `database migrates an empty legacy-only schema`() async throws {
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
    #expect(identifiers == [currentFoundationMigrationIdentifier])
    #expect(tablePresence?.current == true)
    #expect(tablePresence?.legacy == true)
}

@Test func `database rejects a nonempty legacy schema without mutation`() throws {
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
        try database.execute(
            sql: """
            INSERT INTO sessions (id, state, started_at)
            VALUES ('legacy-session', 'active', 1000)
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
        Issue.record("A nonempty legacy database unexpectedly opened.")
    } catch let error as PaperBookPersistenceError {
        #expect(error == .legacyDatabaseContainsData(["sessions"]))
    }

    databaseQueue = try DatabaseQueue(path: paths.databaseURL.path)
    let identifiers = try migrationIdentifiers(
        in: #require(databaseQueue),
    )
    let sessionCount = try databaseQueue?.read {
        try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM sessions")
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
    #expect(currentTableExists == false)
    #expect(schemaAfter == schemaBefore)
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

@Test func `original commit persists file metadata and sequence across reopen`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    let session = try await repository.createSession(
        startedAt: Date(timeIntervalSince1970: 1000),
    )
    let store = try OriginalArtifactStore(paths: paths, repository: repository)
    let encodedImage = Data("encoded-jpeg-original".utf8)
    let result = try await store.commitOriginal(
        OriginalCaptureRequest(
            sessionID: session.id,
            captureSequence: 0,
            capturedAt: Date(timeIntervalSince1970: 2000),
            fileType: .jpeg,
            encodedImage: encodedImage,
        ),
    )
    let artifactURL = try paths.url(forRelativePath: result.artifact.relativePath)

    #expect(try Data(contentsOf: artifactURL) == encodedImage)
    #expect(result.artifact.kind == .original)
    #expect(result.artifact.outputRole == "original")
    #expect(result.artifact.sha256 == sha256(encodedImage))
    #expect(result.artifact.byteCount == Int64(encodedImage.count))
    #expect(result.artifact.uniformTypeIdentifier == "public.jpeg")
    #expect(result.page.captureSequence == 0)
    #expect(try await repository.summary().pendingCommitCount == 0)
    try await repository.close()

    let reopenedRepository = try GRDBLibraryRepository(
        databaseURL: paths.databaseURL,
    )
    let reopenedPages = try await reopenedRepository.pages(sessionID: session.id)
    let reopenedArtifact = try await reopenedRepository.artifact(id: result.artifact.id)

    #expect(reopenedPages == [result.page])
    #expect(reopenedArtifact == result.artifact)
}

@Test func `duplicate capture sequence does not overwrite committed original`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    let session = try await repository.createSession()
    let store = try OriginalArtifactStore(paths: paths, repository: repository)
    let firstBytes = Data("first-original".utf8)
    let firstResult = try await store.commitOriginal(
        OriginalCaptureRequest(
            sessionID: session.id,
            captureSequence: 7,
            capturedAt: Date(),
            fileType: .heic,
            encodedImage: firstBytes,
        ),
    )
    let firstURL = try paths.url(forRelativePath: firstResult.artifact.relativePath)

    do {
        _ = try await store.commitOriginal(
            OriginalCaptureRequest(
                sessionID: session.id,
                captureSequence: 7,
                capturedAt: Date(),
                fileType: .heic,
                encodedImage: Data("replacement".utf8),
            ),
        )
        Issue.record("The duplicate capture sequence unexpectedly succeeded.")
    } catch let error as PaperBookPersistenceError {
        #expect(error == .captureSequenceAlreadyUsed(7))
    }

    #expect(try Data(contentsOf: firstURL) == firstBytes)
    #expect(try await repository.summary().pageCount == 1)
    #expect(try await repository.summary().artifactCount == 1)
    #expect(try await repository.summary().pendingCommitCount == 0)
}

@Test func `artifact publish atomically refuses an existing final path`() throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    try paths.prepareDirectories()
    let fileStore = ArtifactFileStore(paths: paths)
    let stagingURL = paths.stagingURL.appending(path: "staging.jpg")
    let finalURL = paths.originalArtifactsURL.appending(path: "final.jpg")
    let stagingData = Data("new-original".utf8)
    let finalData = Data("existing-original".utf8)
    try stagingData.write(to: stagingURL, options: .withoutOverwriting)
    try finalData.write(to: finalURL, options: .withoutOverwriting)

    do {
        try fileStore.publish(stagingURL: stagingURL, finalURL: finalURL)
        Issue.record("Publishing over an existing final path unexpectedly succeeded.")
    } catch let error as PaperBookPersistenceError {
        #expect(error == .fileAlreadyExists(finalURL.path))
    }

    #expect(try Data(contentsOf: stagingURL) == stagingData)
    #expect(try Data(contentsOf: finalURL) == finalData)
}

@Test func `startup reconciles A valid staging file`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    let session = try await repository.createSession()
    try paths.prepareDirectories()
    let encodedImage = Data("recoverable-original".utf8)
    let commit = pendingCommit(
        sessionID: session.id,
        captureSequence: 3,
        encodedImage: encodedImage,
    )

    try await repository.reserveOriginalCommit(commit)
    let stagingURL = try paths.url(forRelativePath: commit.stagingRelativePath)
    try encodedImage.write(to: stagingURL, options: .withoutOverwriting)

    let pendingSummary = try await repository.summary()
    #expect(pendingSummary.pageCount == 0)
    #expect(pendingSummary.artifactCount == 0)
    #expect(pendingSummary.pendingCommitCount == 1)
    try await repository.close()

    let reopenedRepository = try GRDBLibraryRepository(
        databaseURL: paths.databaseURL,
    )
    let reopenedStore = try OriginalArtifactStore(
        paths: paths,
        repository: reopenedRepository,
    )
    let report = try await reopenedStore.reconcilePendingCommits()
    let finalURL = try paths.url(forRelativePath: commit.finalRelativePath)

    #expect(report.recoveredCommitCount == 1)
    #expect(report.issues.isEmpty)
    #expect(!FileManager.default.fileExists(atPath: stagingURL.path))
    #expect(try Data(contentsOf: finalURL) == encodedImage)
    #expect(try await reopenedRepository.summary().pageCount == 1)
    #expect(try await reopenedRepository.summary().artifactCount == 1)
    #expect(try await reopenedRepository.summary().pendingCommitCount == 0)
}

@Test func `startup reconciles A valid published file`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    let session = try await repository.createSession()
    try paths.prepareDirectories()
    let encodedImage = Data("published-before-database-commit".utf8)
    let commit = pendingCommit(
        sessionID: session.id,
        captureSequence: 5,
        encodedImage: encodedImage,
    )

    try await repository.reserveOriginalCommit(commit)
    let finalURL = try paths.url(forRelativePath: commit.finalRelativePath)
    try encodedImage.write(to: finalURL, options: .withoutOverwriting)
    let pendingSummary = try await repository.summary()
    #expect(pendingSummary.pageCount == 0)
    #expect(pendingSummary.artifactCount == 0)
    #expect(pendingSummary.pendingCommitCount == 1)
    try await repository.close()

    let reopenedRepository = try GRDBLibraryRepository(
        databaseURL: paths.databaseURL,
    )
    let reopenedStore = try OriginalArtifactStore(
        paths: paths,
        repository: reopenedRepository,
    )
    let report = try await reopenedStore.reconcilePendingCommits()
    let summary = try await reopenedRepository.summary()

    #expect(report.recoveredCommitCount == 1)
    #expect(report.issues.isEmpty)
    #expect(try Data(contentsOf: finalURL) == encodedImage)
    #expect(summary.pageCount == 1)
    #expect(summary.artifactCount == 1)
    #expect(summary.pendingCommitCount == 0)
}

@Test func `startup preserves mismatched final file and pending record`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    let session = try await repository.createSession()
    try paths.prepareDirectories()
    let expectedImage = Data("expected-original".utf8)
    let mismatchedImage = Data("mismatched-original".utf8)
    let commit = pendingCommit(
        sessionID: session.id,
        captureSequence: 4,
        encodedImage: expectedImage,
    )

    try await repository.reserveOriginalCommit(commit)
    let finalURL = try paths.url(forRelativePath: commit.finalRelativePath)
    try mismatchedImage.write(to: finalURL, options: .withoutOverwriting)
    try await repository.close()

    let reopenedRepository = try GRDBLibraryRepository(
        databaseURL: paths.databaseURL,
    )
    let reopenedStore = try OriginalArtifactStore(
        paths: paths,
        repository: reopenedRepository,
    )
    let report = try await reopenedStore.reconcilePendingCommits()
    let summary = try await reopenedRepository.summary()

    #expect(report.recoveredCommitCount == 0)
    #expect(report.issues.map(\.code) == [.finalFileMismatch])
    #expect(try Data(contentsOf: finalURL) == mismatchedImage)
    #expect(summary.pageCount == 0)
    #expect(summary.artifactCount == 0)
    #expect(summary.pendingCommitCount == 1)
}

@Test func `startup recovers valid staging beside mismatched final`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    let session = try await repository.createSession()
    try paths.prepareDirectories()
    let expectedImage = Data("recoverable-staging-original".utf8)
    let mismatchedImage = Data("mismatched-published-original".utf8)
    let commit = pendingCommit(
        sessionID: session.id,
        captureSequence: 6,
        encodedImage: expectedImage,
    )

    try await repository.reserveOriginalCommit(commit)
    let stagingURL = try paths.url(forRelativePath: commit.stagingRelativePath)
    let finalURL = try paths.url(forRelativePath: commit.finalRelativePath)
    try expectedImage.write(to: stagingURL, options: .withoutOverwriting)
    try mismatchedImage.write(to: finalURL, options: .withoutOverwriting)
    try await repository.close()

    let reopenedRepository = try GRDBLibraryRepository(
        databaseURL: paths.databaseURL,
    )
    let reopenedStore = try OriginalArtifactStore(
        paths: paths,
        repository: reopenedRepository,
    )
    let report = try await reopenedStore.reconcilePendingCommits()
    let recoveryFiles = try FileManager.default.contentsOfDirectory(
        at: paths.recoveryURL,
        includingPropertiesForKeys: nil,
    )

    #expect(report.recoveredCommitCount == 1)
    #expect(report.issues.isEmpty)
    let quarantinedFile = try #require(report.quarantinedFiles.first)
    #expect(quarantinedFile.sourceRelativePath == commit.finalRelativePath)
    #expect(try Data(contentsOf: finalURL) == expectedImage)
    let recoveryFile = try #require(recoveryFiles.first)
    #expect(try Data(contentsOf: recoveryFile) == mismatchedImage)
    #expect(try await reopenedRepository.summary().pendingCommitCount == 0)
}

@Test func `startup preserves mismatched staging and its reservation`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    let session = try await repository.createSession()
    try paths.prepareDirectories()
    let expectedImage = Data("complete-original".utf8)
    let partialImage = Data("partial".utf8)
    let commit = pendingCommit(
        sessionID: session.id,
        captureSequence: 10,
        encodedImage: expectedImage,
    )
    try await repository.reserveOriginalCommit(commit)
    let stagingURL = try paths.url(forRelativePath: commit.stagingRelativePath)
    try partialImage.write(to: stagingURL, options: .withoutOverwriting)
    try await repository.close()

    let reopenedRepository = try GRDBLibraryRepository(
        databaseURL: paths.databaseURL,
    )
    let reopenedStore = try OriginalArtifactStore(
        paths: paths,
        repository: reopenedRepository,
    )
    let report = try await reopenedStore.reconcileLibrary()

    #expect(report.recoveredCommitCount == 0)
    #expect(report.quarantinedFiles.isEmpty)
    #expect(report.issues.map(\.code) == [.stagingFileMismatch])
    #expect(try Data(contentsOf: stagingURL) == partialImage)
    #expect(try await reopenedRepository.summary().pendingCommitCount == 1)
}

@Test func `startup flags a missing committed artifact for review`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    let session = try await repository.createSession()
    let store = try OriginalArtifactStore(paths: paths, repository: repository)
    let result = try await store.commitOriginal(
        OriginalCaptureRequest(
            sessionID: session.id,
            captureSequence: 8,
            capturedAt: Date(),
            fileType: .jpeg,
            encodedImage: Data("committed-original".utf8),
        ),
    )
    let finalURL = try paths.url(forRelativePath: result.artifact.relativePath)
    try FileManager.default.removeItem(at: finalURL)
    try await repository.close()

    let reopenedRepository = try GRDBLibraryRepository(
        databaseURL: paths.databaseURL,
    )
    let reopenedStore = try OriginalArtifactStore(
        paths: paths,
        repository: reopenedRepository,
    )
    let report = try await reopenedStore.reconcileLibrary()
    let artifact = try await reopenedRepository.artifact(id: result.artifact.id)

    #expect(report.recoveredCommitCount == 0)
    #expect(report.issues.map(\.code) == [.committedArtifactMissing])
    #expect(artifact?.qualityState == .needsReview)
    #expect(try await reopenedRepository.summary().pageCount == 1)
    #expect(try await reopenedRepository.summary().artifactCount == 1)
}

@Test func `startup quarantines untracked artifact and staging files`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    let session = try await repository.createSession()
    let store = try OriginalArtifactStore(paths: paths, repository: repository)
    let originalData = Data("tracked-original".utf8)
    let result = try await store.commitOriginal(
        OriginalCaptureRequest(
            sessionID: session.id,
            captureSequence: 11,
            capturedAt: Date(),
            fileType: .jpeg,
            encodedImage: originalData,
        ),
    )
    let originalURL = try paths.url(forRelativePath: result.artifact.relativePath)
    let untrackedStagingURL = paths.stagingURL.appending(path: "untracked.bin")
    let untrackedArtifactURL = paths.rootURL.appending(
        path: "Artifacts/Detection/untracked.json",
    )
    try Data("untracked-staging".utf8).write(
        to: untrackedStagingURL,
        options: .withoutOverwriting,
    )
    try Data("untracked-artifact".utf8).write(
        to: untrackedArtifactURL,
        options: .withoutOverwriting,
    )
    try await repository.close()

    let reopenedRepository = try GRDBLibraryRepository(
        databaseURL: paths.databaseURL,
    )
    let reopenedStore = try OriginalArtifactStore(
        paths: paths,
        repository: reopenedRepository,
    )
    let report = try await reopenedStore.reconcileLibrary()
    let recoveryFiles = try FileManager.default.contentsOfDirectory(
        at: paths.recoveryURL,
        includingPropertiesForKeys: nil,
    )

    #expect(report.recoveredCommitCount == 0)
    #expect(report.issues.isEmpty)
    #expect(
        report.quarantinedFiles.map(\.sourceRelativePath)
            == [
                "Artifacts/Detection/untracked.json",
                "Staging/untracked.bin",
            ],
    )
    #expect(recoveryFiles.count == 2)
    #expect(try Data(contentsOf: originalURL) == originalData)
    #expect(try await reopenedRepository.artifact(id: result.artifact.id) != nil)
}

@Test func `empty original does not create pending or completed records`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    let session = try await repository.createSession()
    let store = try OriginalArtifactStore(paths: paths, repository: repository)

    do {
        _ = try await store.commitOriginal(
            OriginalCaptureRequest(
                sessionID: session.id,
                captureSequence: 0,
                capturedAt: Date(),
                fileType: .jpeg,
                encodedImage: Data(),
            ),
        )
        Issue.record("An empty original unexpectedly succeeded.")
    } catch let error as PaperBookPersistenceError {
        #expect(error == .emptyOriginalData)
    }

    let summary = try await repository.summary()
    #expect(summary.pageCount == 0)
    #expect(summary.artifactCount == 0)
    #expect(summary.pendingCommitCount == 0)
}

@Test func `failed write without a file releases capture sequence`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    let session = try await repository.createSession()
    let store = try OriginalArtifactStore(paths: paths, repository: repository)
    try FileManager.default.removeItem(at: paths.stagingURL)
    try Data("not-a-directory".utf8).write(
        to: paths.stagingURL,
        options: .withoutOverwriting,
    )
    let request = OriginalCaptureRequest(
        sessionID: session.id,
        captureSequence: 9,
        capturedAt: Date(),
        fileType: .jpeg,
        encodedImage: Data("retryable-original".utf8),
    )

    do {
        _ = try await store.commitOriginal(request)
        Issue.record("Writing through an invalid staging directory unexpectedly succeeded.")
    } catch let error as PaperBookPersistenceError {
        guard case .storageFailure = error else {
            Issue.record("Expected a storage failure, got \(error).")
            return
        }
    }

    #expect(try await repository.summary().pendingCommitCount == 0)

    try FileManager.default.removeItem(at: paths.stagingURL)
    try FileManager.default.createDirectory(
        at: paths.stagingURL,
        withIntermediateDirectories: true,
    )
    let result = try await store.commitOriginal(request)

    #expect(result.page.captureSequence == 9)
    #expect(try await repository.summary().pendingCommitCount == 0)
}

@Test func `partial failed write is quarantined and releases capture sequence`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    let session = try await repository.createSession()
    let partialData = Data("partial".utf8)
    let failingFileStore = ArtifactFileStore(
        paths: paths,
        writeImplementation: { _, url in
            try partialData.write(to: url, options: .withoutOverwriting)
            throw PaperBookPersistenceError.storageFailure(
                "Injected partial write failure.",
            )
        },
    )
    let failingStore = try OriginalArtifactStore(
        paths: paths,
        repository: repository,
        fileStore: failingFileStore,
    )
    let request = OriginalCaptureRequest(
        sessionID: session.id,
        captureSequence: 12,
        capturedAt: Date(),
        fileType: .jpeg,
        encodedImage: Data("retryable-complete-original".utf8),
    )

    do {
        _ = try await failingStore.commitOriginal(request)
        Issue.record("The injected partial write unexpectedly succeeded.")
    } catch let error as PaperBookPersistenceError {
        guard case .storageFailure = error else {
            Issue.record("Expected a storage failure, got \(error).")
            return
        }
    }

    let recoveryFiles = try FileManager.default.contentsOfDirectory(
        at: paths.recoveryURL,
        includingPropertiesForKeys: nil,
    )
    let recoveryFile = try #require(recoveryFiles.first)
    #expect(try Data(contentsOf: recoveryFile) == partialData)
    #expect(try await repository.summary().pendingCommitCount == 0)

    let retryStore = try OriginalArtifactStore(
        paths: paths,
        repository: repository,
    )
    let result = try await retryStore.commitOriginal(request)

    #expect(result.page.captureSequence == 12)
    #expect(try await repository.summary().pendingCommitCount == 0)
}
