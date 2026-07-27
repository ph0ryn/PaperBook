import Foundation

public enum PaperBookPersistenceError: Error, Equatable, Sendable {
    case captureSequenceAlreadyUsed(Int64)
    case databaseFailure(String)
    case databaseForeignKeyCheckFailed([String])
    case databaseIntegrityCheckFailed([String])
    case databaseSchemaTooNew
    case emptyOriginalData
    case fileAlreadyExists(String)
    case fileVerificationFailed(String)
    case invalidCaptureSequence(Int64)
    case invalidRelativePath(String)
    case legacyDatabaseContainsData([String])
    case legacyDatabaseSchemaIncomplete([String])
    case pendingCommitChanged
    case pendingCommitNotFound
    case sessionNotActive
    case sessionNotFound
    case storageFailure(String)
}

extension PaperBookPersistenceError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case let .captureSequenceAlreadyUsed(sequence):
            "Capture sequence \(sequence) is already reserved or committed."
        case let .databaseFailure(detail):
            "The PaperBook database operation failed: \(detail)"
        case let .databaseForeignKeyCheckFailed(details):
            "The PaperBook database has foreign key violations: \(details.joined(separator: "; "))"
        case let .databaseIntegrityCheckFailed(details):
            "The PaperBook database integrity check failed: \(details.joined(separator: "; "))"
        case .databaseSchemaTooNew:
            "The PaperBook database was created by a newer application version."
        case .emptyOriginalData:
            "The original image data is empty."
        case let .fileAlreadyExists(path):
            "The artifact path already exists and will not be overwritten: \(path)"
        case let .fileVerificationFailed(detail):
            "The staged artifact did not pass verification: \(detail)"
        case let .invalidCaptureSequence(sequence):
            "Capture sequence \(sequence) must not be negative."
        case let .invalidRelativePath(path):
            "The artifact path is not a valid library-relative path: \(path)"
        case let .legacyDatabaseContainsData(tables):
            "The PaperBook database uses a legacy schema that contains data "
                + "and cannot be migrated safely. Nonempty tables: "
                + tables.joined(separator: ", ")
        case let .legacyDatabaseSchemaIncomplete(tables):
            "The PaperBook database uses an incomplete legacy schema and "
                + "cannot be migrated safely. Missing tables: "
                + tables.joined(separator: ", ")
        case .pendingCommitChanged:
            "The pending artifact commit no longer matches its reservation."
        case .pendingCommitNotFound:
            "The pending artifact commit was not found."
        case .sessionNotActive:
            "The capture session is not active."
        case .sessionNotFound:
            "The capture session was not found."
        case let .storageFailure(detail):
            "The PaperBook artifact operation failed: \(detail)"
        }
    }
}
