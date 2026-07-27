import Foundation
import GRDB

enum LibraryDatabase {
    private static let currentMigrationIdentifier = "v1_libraryFoundation"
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
            merging: [legacyMigrationIdentifier],
        ) { database, _ in
            try database.execute(sql: LibrarySchema.v1Migration)
        }

        let appliedIdentifiers = try databasePool.read(
            migrator.appliedIdentifiers,
        )
        let supportedIdentifiers = Set(migrator.migrations)
            .union([legacyMigrationIdentifier])
        guard appliedIdentifiers.isSubset(of: supportedIdentifiers) else {
            throw PaperBookPersistenceError.databaseSchemaTooNew
        }

        if appliedIdentifiers.contains(legacyMigrationIdentifier) {
            try validateLegacyFoundation(databasePool)
        }

        try migrator.migrate(databasePool)
    }

    private static func validateLegacyFoundation(
        _ databasePool: DatabasePool,
    ) throws {
        try databasePool.read { database in
            let missingTables = try legacyTableNames.filter {
                try !database.tableExists($0)
            }
            guard missingTables.isEmpty else {
                throw PaperBookPersistenceError
                    .legacyDatabaseSchemaIncomplete(missingTables)
            }

            let nonemptyTables = try legacyTableNames.filter { tableName in
                try Bool.fetchOne(
                    database,
                    sql: "SELECT EXISTS(SELECT 1 FROM \(tableName))",
                ) ?? false
            }
            guard nonemptyTables.isEmpty else {
                throw PaperBookPersistenceError
                    .legacyDatabaseContainsData(nonemptyTables)
            }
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
