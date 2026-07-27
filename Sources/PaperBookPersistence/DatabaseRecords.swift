import Foundation
import GRDB
import PaperBook

struct CaptureSessionRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "captureSession"

    static func databaseDateEncodingStrategy(
        for _: String,
    ) -> DatabaseDateEncodingStrategy {
        .millisecondsSince1970
    }

    static func databaseDateDecodingStrategy(
        for _: String,
    ) -> DatabaseDateDecodingStrategy {
        .millisecondsSince1970
    }

    let id: String
    let state: String
    let startedAt: Date
    let pausedAt: Date?
    let endedAt: Date?

    init(_ session: CaptureSession) {
        id = session.id.description
        state = session.state.rawValue
        startedAt = session.startedAt
        pausedAt = session.pausedAt
        endedAt = session.endedAt
    }

    func model() throws -> CaptureSession {
        guard
            let identifier = UUID(uuidString: id),
            let state = CaptureSessionState(rawValue: state)
        else {
            throw PaperBookPersistenceError.databaseFailure(
                "Invalid captureSession record \(id).",
            )
        }

        return CaptureSession(
            id: CaptureSessionID(rawValue: identifier),
            state: state,
            startedAt: startedAt,
            pausedAt: pausedAt,
            endedAt: endedAt,
        )
    }
}

struct PageRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "page"

    static func databaseDateEncodingStrategy(
        for _: String,
    ) -> DatabaseDateEncodingStrategy {
        .millisecondsSince1970
    }

    static func databaseDateDecodingStrategy(
        for _: String,
    ) -> DatabaseDateDecodingStrategy {
        .millisecondsSince1970
    }

    let id: String
    let sessionID: String
    let captureSequence: Int64
    let capturedAt: Date

    init(_ page: CapturedPage) {
        id = page.id.description
        sessionID = page.sessionID.description
        captureSequence = page.captureSequence
        capturedAt = page.capturedAt
    }

    func model() throws -> CapturedPage {
        guard
            let identifier = UUID(uuidString: id),
            let sessionIdentifier = UUID(uuidString: sessionID)
        else {
            throw PaperBookPersistenceError.databaseFailure(
                "Invalid page record \(id).",
            )
        }

        return CapturedPage(
            id: PageID(rawValue: identifier),
            sessionID: CaptureSessionID(rawValue: sessionIdentifier),
            captureSequence: captureSequence,
            capturedAt: capturedAt,
        )
    }
}

struct ArtifactRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "artifact"

    static func databaseDateEncodingStrategy(
        for _: String,
    ) -> DatabaseDateEncodingStrategy {
        .millisecondsSince1970
    }

    static func databaseDateDecodingStrategy(
        for _: String,
    ) -> DatabaseDateDecodingStrategy {
        .millisecondsSince1970
    }

    let id: String
    let pageID: String
    let kind: String
    let outputRole: String
    let schemaVersion: Int
    let relativePath: String
    let sha256: String
    let byteCount: Int64
    let uniformTypeIdentifier: String
    let createdAt: Date
    let producerJobID: String?
    let qualityState: String

    init(_ artifact: ArtifactMetadata) {
        id = artifact.id.description
        pageID = artifact.pageID.description
        kind = artifact.kind.rawValue
        outputRole = artifact.outputRole
        schemaVersion = artifact.schemaVersion
        relativePath = artifact.relativePath
        sha256 = artifact.sha256
        byteCount = artifact.byteCount
        uniformTypeIdentifier = artifact.uniformTypeIdentifier
        createdAt = artifact.createdAt
        producerJobID = artifact.producerJobID?.description
        qualityState = artifact.qualityState.rawValue
    }

    func model() throws -> ArtifactMetadata {
        guard
            let identifier = UUID(uuidString: id),
            let pageIdentifier = UUID(uuidString: pageID),
            let kind = ArtifactKind(rawValue: kind),
            let qualityState = ArtifactQualityState(rawValue: qualityState),
            schemaVersion == ArtifactMetadata.currentSchemaVersion
        else {
            throw PaperBookPersistenceError.databaseFailure(
                "Invalid artifact record \(id).",
            )
        }

        let producerJobID: JobID?
        if let rawProducerJobID = self.producerJobID {
            guard let identifier = UUID(uuidString: rawProducerJobID) else {
                throw PaperBookPersistenceError.databaseFailure(
                    "Invalid producer job identifier for artifact \(id).",
                )
            }
            producerJobID = JobID(rawValue: identifier)
        } else {
            producerJobID = nil
        }

        return ArtifactMetadata(
            id: ArtifactID(rawValue: identifier),
            pageID: PageID(rawValue: pageIdentifier),
            kind: kind,
            outputRole: outputRole,
            relativePath: relativePath,
            sha256: sha256,
            byteCount: byteCount,
            uniformTypeIdentifier: uniformTypeIdentifier,
            createdAt: createdAt,
            producerJobID: producerJobID,
            qualityState: qualityState,
        )
    }
}

struct PendingFileCommitRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "pendingFileCommit"

    static func databaseDateEncodingStrategy(
        for _: String,
    ) -> DatabaseDateEncodingStrategy {
        .millisecondsSince1970
    }

    static func databaseDateDecodingStrategy(
        for _: String,
    ) -> DatabaseDateDecodingStrategy {
        .millisecondsSince1970
    }

    let commitGroupID: String
    let artifactID: String
    let sessionID: String
    let pageID: String
    let captureSequence: Int64
    let capturedAt: Date
    let stagingRelativePath: String
    let finalRelativePath: String
    let sha256: String
    let byteCount: Int64
    let uniformTypeIdentifier: String
    let createdAt: Date
    let operation: String
    let artifactSchemaVersion: Int
    let outputRole: String
    let artifactKind: String
    let producerJobID: String?
    let qualityState: String

    init(_ commit: PendingOriginalCommit) {
        commitGroupID = commit.commitGroupID.description
        artifactID = commit.artifactID.description
        sessionID = commit.sessionID.description
        pageID = commit.pageID.description
        captureSequence = commit.captureSequence
        capturedAt = commit.capturedAt
        stagingRelativePath = commit.stagingRelativePath
        finalRelativePath = commit.finalRelativePath
        sha256 = commit.sha256
        byteCount = commit.byteCount
        uniformTypeIdentifier = commit.uniformTypeIdentifier
        createdAt = commit.createdAt
        operation = PendingOriginalCommit.operation
        artifactSchemaVersion = PendingOriginalCommit.artifactSchemaVersion
        outputRole = PendingOriginalCommit.outputRole
        artifactKind = ArtifactKind.original.rawValue
        producerJobID = nil
        qualityState = ArtifactQualityState.accepted.rawValue
    }

    init(_ commit: PendingDerivedCommit) {
        commitGroupID = commit.commitGroupID.description
        artifactID = commit.artifactID.description
        sessionID = commit.sessionID.description
        pageID = commit.pageID.description
        captureSequence = commit.captureSequence
        capturedAt = commit.capturedAt
        stagingRelativePath = commit.stagingRelativePath
        finalRelativePath = commit.finalRelativePath
        sha256 = commit.sha256
        byteCount = commit.byteCount
        uniformTypeIdentifier = commit.uniformTypeIdentifier
        createdAt = commit.createdAt
        operation = PendingDerivedCommit.operation
        artifactSchemaVersion = PendingDerivedCommit.artifactSchemaVersion
        outputRole = commit.outputRole
        artifactKind = commit.kind.rawValue
        producerJobID = commit.producerJobID?.description
        qualityState = commit.qualityState.rawValue
    }

    func model() throws -> PendingFileCommit {
        guard
            let commitGroupIdentifier = UUID(uuidString: commitGroupID),
            let artifactIdentifier = UUID(uuidString: artifactID),
            let sessionIdentifier = UUID(uuidString: sessionID),
            let pageIdentifier = UUID(uuidString: pageID),
            artifactSchemaVersion == ArtifactMetadata.currentSchemaVersion,
            let kind = ArtifactKind(rawValue: artifactKind),
            let qualityState = ArtifactQualityState(rawValue: qualityState)
        else {
            throw PaperBookPersistenceError.databaseFailure(
                "Invalid pendingFileCommit record \(commitGroupID)/\(artifactID).",
            )
        }

        if operation == PendingOriginalCommit.operation {
            guard
                kind == .original,
                outputRole == PendingOriginalCommit.outputRole,
                producerJobID == nil,
                qualityState == .accepted
            else {
                throw PaperBookPersistenceError.databaseFailure(
                    "Invalid original pendingFileCommit record \(commitGroupID)/\(artifactID).",
                )
            }
            return .original(
                PendingOriginalCommit(
                    commitGroupID: CommitGroupID(rawValue: commitGroupIdentifier),
                    artifactID: ArtifactID(rawValue: artifactIdentifier),
                    sessionID: CaptureSessionID(rawValue: sessionIdentifier),
                    pageID: PageID(rawValue: pageIdentifier),
                    captureSequence: captureSequence,
                    capturedAt: capturedAt,
                    stagingRelativePath: stagingRelativePath,
                    finalRelativePath: finalRelativePath,
                    sha256: sha256,
                    byteCount: byteCount,
                    uniformTypeIdentifier: uniformTypeIdentifier,
                    createdAt: createdAt,
                ),
            )
        }

        guard operation == PendingDerivedCommit.operation,
              kind != .original,
              !outputRole.isEmpty
        else {
            throw PaperBookPersistenceError.databaseFailure(
                "Invalid derived pendingFileCommit record \(commitGroupID)/\(artifactID).",
            )
        }

        let producerJobIdentifier: JobID?
        if let rawProducerJobID = producerJobID {
            guard let identifier = UUID(uuidString: rawProducerJobID) else {
                throw PaperBookPersistenceError.databaseFailure(
                    "Invalid producer job identifier for pending artifact \(artifactID).",
                )
            }
            producerJobIdentifier = JobID(rawValue: identifier)
        } else {
            producerJobIdentifier = nil
        }

        return .derived(
            PendingDerivedCommit(
                commitGroupID: CommitGroupID(rawValue: commitGroupIdentifier),
                artifactID: ArtifactID(rawValue: artifactIdentifier),
                sessionID: CaptureSessionID(rawValue: sessionIdentifier),
                pageID: PageID(rawValue: pageIdentifier),
                captureSequence: captureSequence,
                capturedAt: capturedAt,
                stagingRelativePath: stagingRelativePath,
                finalRelativePath: finalRelativePath,
                sha256: sha256,
                byteCount: byteCount,
                uniformTypeIdentifier: uniformTypeIdentifier,
                createdAt: createdAt,
                kind: kind,
                outputRole: outputRole,
                producerJobID: producerJobIdentifier,
                qualityState: qualityState,
            ),
        )
    }
}

enum PendingFileCommit {
    case original(PendingOriginalCommit)
    case derived(PendingDerivedCommit)
}

struct PendingOriginalCommit: Equatable {
    static let operation = "createOriginal"
    static let artifactSchemaVersion = ArtifactMetadata.currentSchemaVersion
    static let outputRole = "original"

    let commitGroupID: CommitGroupID
    let artifactID: ArtifactID
    let sessionID: CaptureSessionID
    let pageID: PageID
    let captureSequence: Int64
    let capturedAt: Date
    let stagingRelativePath: String
    let finalRelativePath: String
    let sha256: String
    let byteCount: Int64
    let uniformTypeIdentifier: String
    let createdAt: Date

    func matchesReservation(_ other: PendingOriginalCommit) -> Bool {
        commitGroupID == other.commitGroupID
            && artifactID == other.artifactID
            && sessionID == other.sessionID
            && pageID == other.pageID
            && captureSequence == other.captureSequence
            && capturedAt.databaseMilliseconds == other.capturedAt.databaseMilliseconds
            && stagingRelativePath == other.stagingRelativePath
            && finalRelativePath == other.finalRelativePath
            && sha256 == other.sha256
            && byteCount == other.byteCount
            && uniformTypeIdentifier == other.uniformTypeIdentifier
            && createdAt.databaseMilliseconds == other.createdAt.databaseMilliseconds
    }

    var page: CapturedPage {
        CapturedPage(
            id: pageID,
            sessionID: sessionID,
            captureSequence: captureSequence,
            capturedAt: capturedAt,
        )
    }

    var artifact: ArtifactMetadata {
        ArtifactMetadata(
            id: artifactID,
            pageID: pageID,
            kind: .original,
            outputRole: Self.outputRole,
            relativePath: finalRelativePath,
            sha256: sha256,
            byteCount: byteCount,
            uniformTypeIdentifier: uniformTypeIdentifier,
            createdAt: createdAt,
            producerJobID: nil,
            qualityState: .accepted,
        )
    }
}

struct PendingDerivedCommit: Equatable {
    static let operation = "createDerived"
    static let artifactSchemaVersion = ArtifactMetadata.currentSchemaVersion

    let commitGroupID: CommitGroupID
    let artifactID: ArtifactID
    let sessionID: CaptureSessionID
    let pageID: PageID
    let captureSequence: Int64
    let capturedAt: Date
    let stagingRelativePath: String
    let finalRelativePath: String
    let sha256: String
    let byteCount: Int64
    let uniformTypeIdentifier: String
    let createdAt: Date
    let kind: ArtifactKind
    let outputRole: String
    let producerJobID: JobID?
    let qualityState: ArtifactQualityState

    var artifact: ArtifactMetadata {
        ArtifactMetadata(
            id: artifactID,
            pageID: pageID,
            kind: kind,
            outputRole: outputRole,
            relativePath: finalRelativePath,
            sha256: sha256,
            byteCount: byteCount,
            uniformTypeIdentifier: uniformTypeIdentifier,
            createdAt: createdAt,
            producerJobID: producerJobID,
            qualityState: qualityState,
        )
    }

    func matchesReservation(_ other: PendingDerivedCommit) -> Bool {
        commitGroupID == other.commitGroupID
            && artifactID == other.artifactID
            && sessionID == other.sessionID
            && pageID == other.pageID
            && captureSequence == other.captureSequence
            && capturedAt.databaseMilliseconds == other.capturedAt.databaseMilliseconds
            && stagingRelativePath == other.stagingRelativePath
            && finalRelativePath == other.finalRelativePath
            && sha256 == other.sha256
            && byteCount == other.byteCount
            && uniformTypeIdentifier == other.uniformTypeIdentifier
            && createdAt.databaseMilliseconds == other.createdAt.databaseMilliseconds
            && kind == other.kind
            && outputRole == other.outputRole
            && producerJobID == other.producerJobID
            && qualityState == other.qualityState
    }
}

private extension Date {
    var databaseMilliseconds: Int64 {
        Int64(floor(timeIntervalSince1970 * 1000))
    }
}
