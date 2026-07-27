import CryptoKit
import Foundation
import GRDB
import PaperBook
@testable import PaperBookPersistence

func temporaryLibraryPaths() -> PaperBookLibraryPaths {
    PaperBookLibraryPaths(
        rootURL: FileManager.default.temporaryDirectory.appending(
            path: "PaperBookTests-\(UUID().uuidString)",
            directoryHint: .isDirectory,
        ),
    )
}

func pendingCommit(
    sessionID: CaptureSessionID,
    captureSequence: Int64,
    encodedImage: Data,
) -> PendingOriginalCommit {
    let artifactID = ArtifactID()
    let fileName = "\(artifactID).jpg"

    return PendingOriginalCommit(
        commitGroupID: CommitGroupID(),
        artifactID: artifactID,
        sessionID: sessionID,
        pageID: PageID(),
        captureSequence: captureSequence,
        capturedAt: Date(timeIntervalSince1970: 2000),
        stagingRelativePath: "Staging/\(fileName)",
        finalRelativePath: "Artifacts/Originals/\(fileName)",
        sha256: sha256(encodedImage),
        byteCount: Int64(encodedImage.count),
        uniformTypeIdentifier: "public.jpeg",
        createdAt: Date(timeIntervalSince1970: 2000),
    )
}

func sha256(_ data: Data) -> String {
    SHA256.hash(data: data)
        .map { String(format: "%02x", $0) }
        .joined()
}

let legacyFoundationMigrationIdentifier = "foundation-v1"
let previousCurrentMigrationIdentifier =
    "v1_libraryFoundation"
let currentFoundationMigrationIdentifier =
    "v2_mergeLegacyFoundation"
let derivedArtifactMigrationIdentifier =
    "v3_genericArtifactCommit"

let legacyFoundationMigrationSQL = """
CREATE TABLE sessions (
    id TEXT PRIMARY KEY NOT NULL,
    state TEXT NOT NULL CHECK (state IN ('active', 'paused', 'ended')),
    started_at REAL NOT NULL,
    ended_at REAL
);

CREATE TABLE pages (
    id TEXT PRIMARY KEY NOT NULL,
    session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
    capture_sequence INTEGER NOT NULL CHECK (capture_sequence > 0),
    original_artifact_id TEXT,
    created_at REAL NOT NULL,
    UNIQUE (session_id, capture_sequence)
);

CREATE TABLE artifacts (
    id TEXT PRIMARY KEY NOT NULL,
    page_id TEXT NOT NULL REFERENCES pages(id) ON DELETE CASCADE,
    kind TEXT NOT NULL,
    output_role TEXT NOT NULL,
    schema_version INTEGER NOT NULL,
    relative_path TEXT NOT NULL UNIQUE,
    sha256 TEXT NOT NULL,
    byte_length INTEGER NOT NULL CHECK (byte_length >= 0),
    ut_type TEXT NOT NULL,
    created_at REAL NOT NULL,
    producer_job_id TEXT,
    quality_state TEXT NOT NULL,
    metadata_json TEXT NOT NULL
);

CREATE TABLE artifact_inputs (
    output_artifact_id TEXT NOT NULL
        REFERENCES artifacts(id) ON DELETE CASCADE,
    input_artifact_id TEXT NOT NULL
        REFERENCES artifacts(id) ON DELETE RESTRICT,
    role TEXT NOT NULL,
    PRIMARY KEY (output_artifact_id, input_artifact_id, role)
);

CREATE TABLE pipeline_runs (
    id TEXT PRIMARY KEY NOT NULL,
    page_id TEXT NOT NULL REFERENCES pages(id) ON DELETE CASCADE,
    kind TEXT NOT NULL,
    created_at REAL NOT NULL
);

CREATE TABLE jobs (
    id TEXT PRIMARY KEY NOT NULL,
    page_id TEXT NOT NULL REFERENCES pages(id) ON DELETE CASCADE,
    pipeline_run_id TEXT NOT NULL
        REFERENCES pipeline_runs(id) ON DELETE CASCADE,
    kind TEXT NOT NULL,
    state TEXT NOT NULL,
    input_artifact_id TEXT NOT NULL
        REFERENCES artifacts(id) ON DELETE RESTRICT,
    created_at REAL NOT NULL,
    updated_at REAL NOT NULL,
    active_attempt_id TEXT
);

CREATE TABLE job_attempts (
    id TEXT PRIMARY KEY NOT NULL,
    job_id TEXT NOT NULL REFERENCES jobs(id) ON DELETE CASCADE,
    state TEXT NOT NULL,
    started_at REAL NOT NULL,
    finished_at REAL,
    error_code TEXT,
    error_message TEXT
);

CREATE TABLE pending_file_commits (
    commit_group_id TEXT PRIMARY KEY NOT NULL,
    session_id TEXT NOT NULL,
    page_id TEXT NOT NULL,
    artifact_id TEXT NOT NULL,
    pipeline_run_id TEXT NOT NULL,
    job_id TEXT NOT NULL,
    capture_sequence INTEGER NOT NULL CHECK (capture_sequence > 0),
    created_at REAL NOT NULL,
    content_type TEXT NOT NULL,
    artifact_kind TEXT NOT NULL,
    output_role TEXT NOT NULL,
    job_kind TEXT NOT NULL,
    final_relative_path TEXT NOT NULL,
    staging_relative_path TEXT NOT NULL,
    sha256 TEXT NOT NULL,
    byte_length INTEGER NOT NULL CHECK (byte_length >= 0),
    metadata_json TEXT NOT NULL,
    UNIQUE (session_id, capture_sequence)
);

CREATE INDEX pages_session_sequence
    ON pages(session_id, capture_sequence);
CREATE INDEX jobs_state_created_at
    ON jobs(state, created_at);
CREATE INDEX pending_file_commits_session_sequence
    ON pending_file_commits(session_id, capture_sequence);
"""

func installLegacyFoundation(
    in databaseQueue: DatabaseQueue,
    populate: ((Database) throws -> Void)? = nil,
) throws {
    try databaseQueue.write { database in
        try database.execute(sql: legacyFoundationMigrationSQL)
        try database.execute(
            sql: """
            CREATE TABLE IF NOT EXISTS grdb_migrations (
                identifier TEXT NOT NULL PRIMARY KEY
            );
            INSERT INTO grdb_migrations (identifier) VALUES (?);
            """,
            arguments: [legacyFoundationMigrationIdentifier],
        )
        try populate?(database)
    }
}

func installCurrentFoundationV1(
    in databaseQueue: DatabaseQueue,
    populate: ((Database) throws -> Void)? = nil,
) throws {
    try databaseQueue.write { database in
        try database.execute(sql: LibrarySchema.v1Migration)
        try database.execute(
            sql: """
            CREATE TABLE IF NOT EXISTS grdb_migrations (
                identifier TEXT NOT NULL PRIMARY KEY
            );
            INSERT INTO grdb_migrations (identifier) VALUES (?);
            """,
            arguments: [previousCurrentMigrationIdentifier],
        )
        try populate?(database)
    }
}

func insertLegacySession(
    in database: Database,
    id: String,
    state: String,
    startedAt: Double,
    endedAt: Double?,
) throws {
    try database.execute(
        sql: """
        INSERT INTO sessions (id, state, started_at, ended_at)
        VALUES (?, ?, ?, ?)
        """,
        arguments: [id, state, startedAt, endedAt],
    )
}

func migrationIdentifiers(
    in databaseQueue: DatabaseQueue,
) throws -> [String] {
    try databaseQueue.read { database in
        try String.fetchAll(
            database,
            sql: "SELECT identifier FROM grdb_migrations ORDER BY identifier",
        )
    }
}
