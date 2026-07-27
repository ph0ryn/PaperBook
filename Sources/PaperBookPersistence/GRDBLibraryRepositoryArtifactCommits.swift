import GRDB
import PaperBook

extension GRDBLibraryRepository {
    func pendingOriginalCommits() throws -> [PendingOriginalCommit] {
        try performDatabaseOperation {
            try databasePool.read { database in
                try PendingFileCommitRecord
                    .filter(Column("operation") == PendingOriginalCommit.operation)
                    .order(Column("createdAt"), Column("artifactID"))
                    .fetchAll(database)
                    .compactMap { record in
                        guard case let .original(commit) = try record.model() else {
                            return nil
                        }
                        return commit
                    }
            }
        }
    }

    func pendingDerivedCommits() throws -> [PendingDerivedCommit] {
        try performDatabaseOperation {
            try databasePool.read { database in
                try PendingFileCommitRecord
                    .filter(Column("operation") == PendingDerivedCommit.operation)
                    .order(Column("createdAt"), Column("artifactID"))
                    .fetchAll(database)
                    .compactMap { record in
                        guard case let .derived(commit) = try record.model() else {
                            return nil
                        }
                        return commit
                    }
            }
        }
    }

    func reserveDerivedCommit(_ commit: PendingDerivedCommit) throws {
        try performDatabaseOperation {
            try databasePool.write { database in
                guard try PageRecord.fetchOne(
                    database,
                    key: commit.pageID.description,
                ) != nil else {
                    throw PaperBookPersistenceError.pageNotFound
                }

                try PendingFileCommitRecord(commit).insert(database)
            }
        }
    }

    func completeDerivedCommit(
        _ commit: PendingDerivedCommit,
    ) throws -> ArtifactMetadata {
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

                guard case let .derived(storedCommit) = try record.model(),
                      storedCommit.matchesReservation(commit)
                else {
                    throw PaperBookPersistenceError.pendingCommitChanged
                }

                try ArtifactRecord(commit.artifact).insert(database)
                guard try record.delete(database) else {
                    throw PaperBookPersistenceError.pendingCommitNotFound
                }
                return commit.artifact
            }
        }
    }

    func cancelPendingDerivedCommit(_ commit: PendingDerivedCommit) throws {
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

                guard case let .derived(storedCommit) = try record.model(),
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
}
