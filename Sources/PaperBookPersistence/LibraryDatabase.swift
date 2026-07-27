import Foundation
import GRDB

enum LibraryDatabase {
    private struct LegacySession {
        let identifier: String
        let state: String
        let startedAtMilliseconds: Int64
        let endedAtMilliseconds: Int64?
    }

    private static let currentMigrationIdentifier =
        "v2_mergeLegacyFoundation"
    private static let derivedArtifactMigrationIdentifier =
        "v3_genericArtifactCommit"
    private static let previousCurrentMigrationIdentifier =
        "v1_libraryFoundation"
    private static let legacyMigrationIdentifier = "foundation-v1"
    private static let legacyTableNames = [
        "sessions",
        "pages",
        "artifacts",
        "artifact_inputs",
        "pipeline_runs",
        "jobs",
        "job_attempts",
        "pending_file_commits",
    ]
    private static let legacyPayloadTableNames = Array(
        legacyTableNames.dropFirst(),
    )
    private static let currentTableNames = [
        "captureSession",
        "page",
        "artifact",
        "pendingFileCommit",
    ]

    static func open(at databaseURL: URL) throws -> DatabasePool {
        var configuration = Configuration()
        configuration.busyMode = .timeout(5)
        configuration.journalMode = .wal
        configuration.prepareDatabase { database in
            try database.execute(sql: "PRAGMA busy_timeout = 5000")
            try database.execute(sql: "PRAGMA foreign_keys = ON")
            try database.execute(sql: "PRAGMA synchronous = FULL")
        }

        let databasePool = try DatabasePool(
            path: databaseURL.path(percentEncoded: false),
            configuration: configuration,
        )

        try databasePool.writeWithoutTransaction { database in
            try database.execute(sql: "PRAGMA synchronous = FULL")
        }
        try migrate(databasePool)
        try verifyIntegrity(databasePool)
        return databasePool
    }

    private static func migrate(_ databasePool: DatabasePool) throws {
        var migrator = DatabaseMigrator()
        migrator.registerMigration(
            currentMigrationIdentifier,
            merging: [
                previousCurrentMigrationIdentifier,
                legacyMigrationIdentifier,
            ],
        ) { database, appliedIdentifiers in
            let hasLegacyFoundation = appliedIdentifiers
                .contains(legacyMigrationIdentifier)
            let hasCurrentFoundation = appliedIdentifiers
                .contains(previousCurrentMigrationIdentifier)

            var legacySessions = [LegacySession]()
            if hasLegacyFoundation {
                legacySessions = try validateLegacyFoundation(
                    database,
                    currentSchemaExpected: hasCurrentFoundation,
                )
            }
            if !hasCurrentFoundation {
                try database.execute(sql: LibrarySchema.v1Migration)
            }
            if hasLegacyFoundation {
                try copyLegacySessions(database, sessions: legacySessions)
            }
        }
        migrator.registerMigration(derivedArtifactMigrationIdentifier) { database in
            try database.execute(sql: LibrarySchema.v3DerivedArtifactMigration)
        }

        let appliedIdentifiers = try databasePool.read(
            migrator.appliedIdentifiers,
        )
        let supportedIdentifiers = Set(migrator.migrations)
            .union([
                previousCurrentMigrationIdentifier,
                legacyMigrationIdentifier,
            ])
        guard appliedIdentifiers.isSubset(of: supportedIdentifiers) else {
            throw PaperBookPersistenceError.databaseSchemaTooNew
        }

        if appliedIdentifiers.contains(legacyMigrationIdentifier) {
            try databasePool.read { database in
                if appliedIdentifiers.contains(currentMigrationIdentifier) {
                    try validateLegacyTablesAfterCurrentMigration(database)
                } else {
                    _ = try validateLegacyFoundation(
                        database,
                        currentSchemaExpected: appliedIdentifiers
                            .contains(previousCurrentMigrationIdentifier),
                    )
                }
            }
        }

        try migrator.migrate(databasePool)
    }

    private static func validateLegacyFoundation(
        _ database: Database,
        currentSchemaExpected: Bool,
    ) throws -> [LegacySession] {
        let missingLegacyTables = try legacyTableNames.filter {
            try !database.tableExists($0)
        }
        guard missingLegacyTables.isEmpty else {
            throw PaperBookPersistenceError
                .legacyDatabaseSchemaIncomplete(missingLegacyTables)
        }

        let nonemptyPayloadTables = try nonemptyTables(
            legacyPayloadTableNames,
            in: database,
        )
        guard nonemptyPayloadTables.isEmpty else {
            throw PaperBookPersistenceError
                .legacyDatabaseContainsData(nonemptyPayloadTables)
        }

        let legacySessions = try validateLegacySessions(database)

        let existingCurrentTables = try currentTableNames.filter {
            try database.tableExists($0)
        }
        if currentSchemaExpected {
            let missingCurrentTables = currentTableNames.filter {
                !existingCurrentTables.contains($0)
            }
            guard missingCurrentTables.isEmpty else {
                throw PaperBookPersistenceError
                    .legacyDatabaseCurrentSchemaMismatch(
                        missingCurrentTables.map { "missing \($0)" },
                    )
            }

            if !legacySessions.isEmpty {
                let nonemptyCurrentTables = try nonemptyTables(
                    currentTableNames,
                    in: database,
                )
                guard nonemptyCurrentTables.isEmpty else {
                    throw PaperBookPersistenceError
                        .legacyDatabaseCurrentSchemaContainsData(
                            nonemptyCurrentTables,
                        )
                }
            }
        } else {
            guard existingCurrentTables.isEmpty else {
                throw PaperBookPersistenceError
                    .legacyDatabaseCurrentSchemaMismatch(
                        existingCurrentTables.map { "unexpected \($0)" },
                    )
            }
        }

        return legacySessions
    }

    private static func validateLegacyTablesAfterCurrentMigration(
        _ database: Database,
    ) throws {
        let missingLegacyTables = try legacyTableNames.filter {
            try !database.tableExists($0)
        }
        guard missingLegacyTables.isEmpty else {
            throw PaperBookPersistenceError
                .legacyDatabaseSchemaIncomplete(missingLegacyTables)
        }

        let nonemptyLegacyTables = try nonemptyTables(
            legacyTableNames,
            in: database,
        )
        guard nonemptyLegacyTables.isEmpty else {
            throw PaperBookPersistenceError
                .legacyDatabaseCurrentSchemaMismatch(
                    [
                        "legacy data remains after \(currentMigrationIdentifier): "
                            + nonemptyLegacyTables.joined(separator: ", "),
                    ],
                )
        }
    }

    private static func validateLegacySessions(
        _ database: Database,
    ) throws -> [LegacySession] {
        let invalidStorage = try Bool.fetchOne(
            database,
            sql: """
            SELECT EXISTS(
                SELECT 1
                FROM sessions
                WHERE typeof(id) <> 'text'
                   OR typeof(state) <> 'text'
                   OR typeof(started_at) NOT IN ('integer', 'real')
                   OR (
                       ended_at IS NOT NULL
                       AND typeof(ended_at) NOT IN ('integer', 'real')
                   )
            )
            """,
        ) ?? true
        guard !invalidStorage else {
            throw PaperBookPersistenceError.legacyDatabaseSessionInvalid(
                "The legacy session uses unsupported value types.",
            )
        }

        var normalizedIdentifiers = Set<String>()
        var sessions = [LegacySession]()
        let rows = try Row.fetchAll(
            database,
            sql: """
            SELECT id, state, started_at, ended_at
            FROM sessions
            ORDER BY rowid
            """,
        )
        for row in rows {
            let identifier: String = row["id"]
            let state: String = row["state"]
            let startedAt: Double = row["started_at"]
            let endedAt: Double? = row["ended_at"]

            guard
                let uuid = UUID(uuidString: identifier),
                ["active", "paused", "ended"].contains(state)
            else {
                throw PaperBookPersistenceError
                    .legacyDatabaseSessionInvalid(
                        "The legacy session metadata is invalid.",
                    )
            }

            let normalizedIdentifier = uuid.uuidString.lowercased()
            guard normalizedIdentifiers.insert(normalizedIdentifier).inserted else {
                throw PaperBookPersistenceError
                    .legacyDatabaseSessionInvalid(
                        "Legacy session identifiers collide after UUID normalization.",
                    )
            }

            let startedAtMilliseconds = try millisecondsSince1970(
                startedAt,
                field: "started_at",
            )
            let endedAtMilliseconds = try endedAt.map {
                try millisecondsSince1970($0, field: "ended_at")
            }

            sessions.append(
                LegacySession(
                    identifier: normalizedIdentifier,
                    state: state,
                    startedAtMilliseconds: startedAtMilliseconds,
                    endedAtMilliseconds: endedAtMilliseconds,
                ),
            )
        }

        return sessions
    }

    private static func millisecondsSince1970(
        _ seconds: Double,
        field: String,
    ) throws -> Int64 {
        guard seconds.isFinite, seconds >= 0 else {
            throw PaperBookPersistenceError.legacyDatabaseSessionInvalid(
                "Legacy \(field) must be a finite, non-negative timestamp.",
            )
        }

        let milliseconds = seconds * 1000
        let int64UpperBound = Double(Int64.max)
        guard milliseconds.isFinite, milliseconds < int64UpperBound else {
            throw PaperBookPersistenceError.legacyDatabaseSessionInvalid(
                "Legacy \(field) is outside the supported millisecond range.",
            )
        }
        return Int64(floor(milliseconds))
    }

    private static func copyLegacySessions(
        _ database: Database,
        sessions: [LegacySession],
    ) throws {
        let currentSessionCount = try Int.fetchOne(
            database,
            sql: "SELECT COUNT(*) FROM captureSession",
        ) ?? 0
        for session in sessions {
            try database.execute(
                sql: """
                INSERT INTO captureSession (
                    id,
                    state,
                    startedAt,
                    pausedAt,
                    endedAt
                )
                VALUES (?, ?, ?, NULL, ?)
                """,
                arguments: [
                    session.identifier,
                    session.state,
                    session.startedAtMilliseconds,
                    session.endedAtMilliseconds,
                ],
            )
        }
        let copiedSessionCount = try Int.fetchOne(
            database,
            sql: "SELECT COUNT(*) FROM captureSession",
        ) ?? 0
        guard copiedSessionCount - currentSessionCount == sessions.count else {
            throw PaperBookPersistenceError.databaseFailure(
                "The legacy capture sessions were not copied completely.",
            )
        }
    }

    private static func nonemptyTables(
        _ tableNames: [String],
        in database: Database,
    ) throws -> [String] {
        try tableNames.filter { tableName in
            try Bool.fetchOne(
                database,
                sql: "SELECT EXISTS(SELECT 1 FROM \(tableName))",
            ) ?? false
        }
    }

    private static func verifyIntegrity(_ databasePool: DatabasePool) throws {
        let quickCheckRows = try databasePool.read { database in
            try String.fetchAll(database, sql: "PRAGMA quick_check")
        }
        guard quickCheckRows == ["ok"] else {
            throw PaperBookPersistenceError.databaseIntegrityCheckFailed(quickCheckRows)
        }

        let foreignKeyRows = try databasePool.read { database in
            try Row.fetchAll(database, sql: "PRAGMA foreign_key_check")
                .map(\.description)
        }
        guard foreignKeyRows.isEmpty else {
            throw PaperBookPersistenceError.databaseForeignKeyCheckFailed(foreignKeyRows)
        }
    }
}
