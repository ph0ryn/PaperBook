import Foundation
import GRDB

enum LibraryDatabase {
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
        migrator.registerMigration("v1_libraryFoundation") { database in
            try database.execute(sql: LibrarySchema.v1Migration)
        }
        let hasBeenSuperseded = try databasePool.read(migrator.hasBeenSuperseded)
        guard !hasBeenSuperseded else {
            throw PaperBookPersistenceError.databaseSchemaTooNew
        }
        try migrator.migrate(databasePool)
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
