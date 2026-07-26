import Foundation

public enum CaptureSessionState: String, Codable, CaseIterable, Sendable {
    case active
    case paused
    case ended
}

public struct CaptureSession: Codable, Equatable, Identifiable, Sendable {
    public let id: CaptureSessionID
    public let state: CaptureSessionState
    public let startedAt: Date
    public let pausedAt: Date?
    public let endedAt: Date?

    public init(
        id: CaptureSessionID,
        state: CaptureSessionState,
        startedAt: Date,
        pausedAt: Date? = nil,
        endedAt: Date? = nil,
    ) {
        self.id = id
        self.state = state
        self.startedAt = startedAt
        self.pausedAt = pausedAt
        self.endedAt = endedAt
    }
}

public enum ArtifactKind: String, Codable, CaseIterable, Sendable {
    case original
    case documentDetection
    case segmentationMask
    case documentGeometry
    case correctedImage
    case ocrDocument
    case markdown
    case markdownSourceMap
}

public enum ArtifactQualityState: String, Codable, CaseIterable, Sendable {
    case accepted
    case needsReview
    case stale
}

public enum ArtifactMetadataContractError: Error, Equatable, Sendable {
    case unsupportedSchemaVersion(Int)
}

public struct CapturedPage: Codable, Equatable, Identifiable, Sendable {
    public let id: PageID
    public let sessionID: CaptureSessionID
    public let captureSequence: Int64
    public let capturedAt: Date

    public init(
        id: PageID,
        sessionID: CaptureSessionID,
        captureSequence: Int64,
        capturedAt: Date,
    ) {
        self.id = id
        self.sessionID = sessionID
        self.captureSequence = captureSequence
        self.capturedAt = capturedAt
    }
}

public struct ArtifactMetadata: Codable, Equatable, Identifiable, Sendable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let id: ArtifactID
    public let pageID: PageID
    public let kind: ArtifactKind
    public let outputRole: String
    public let relativePath: String
    public let sha256: String
    public let byteCount: Int64
    public let uniformTypeIdentifier: String
    public let createdAt: Date
    public let producerJobID: JobID?
    public let qualityState: ArtifactQualityState

    public init(
        id: ArtifactID,
        pageID: PageID,
        kind: ArtifactKind,
        outputRole: String,
        relativePath: String,
        sha256: String,
        byteCount: Int64,
        uniformTypeIdentifier: String,
        createdAt: Date,
        producerJobID: JobID?,
        qualityState: ArtifactQualityState,
    ) {
        schemaVersion = ArtifactMetadata.currentSchemaVersion
        self.id = id
        self.pageID = pageID
        self.kind = kind
        self.outputRole = outputRole
        self.relativePath = relativePath
        self.sha256 = sha256
        self.byteCount = byteCount
        self.uniformTypeIdentifier = uniformTypeIdentifier
        self.createdAt = CanonicalJSON.dateWithContractPrecision(createdAt)
        self.producerJobID = producerJobID
        self.qualityState = qualityState
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)

        guard schemaVersion == ArtifactMetadata.currentSchemaVersion else {
            throw ArtifactMetadataContractError.unsupportedSchemaVersion(schemaVersion)
        }

        self.schemaVersion = schemaVersion
        id = try container.decode(ArtifactID.self, forKey: .id)
        pageID = try container.decode(PageID.self, forKey: .pageID)
        kind = try container.decode(ArtifactKind.self, forKey: .kind)
        outputRole = try container.decode(String.self, forKey: .outputRole)
        relativePath = try container.decode(String.self, forKey: .relativePath)
        sha256 = try container.decode(String.self, forKey: .sha256)
        byteCount = try container.decode(Int64.self, forKey: .byteCount)
        uniformTypeIdentifier = try container.decode(
            String.self,
            forKey: .uniformTypeIdentifier,
        )
        createdAt = try CanonicalJSON.dateWithContractPrecision(
            container.decode(Date.self, forKey: .createdAt),
        )
        producerJobID = try container.decodeIfPresent(
            JobID.self,
            forKey: .producerJobID,
        )
        qualityState = try container.decode(
            ArtifactQualityState.self,
            forKey: .qualityState,
        )
    }
}

public enum OriginalImageFileType: String, Codable, CaseIterable, Sendable {
    case heic
    case jpeg

    public var fileExtension: String {
        switch self {
        case .heic:
            "heic"
        case .jpeg:
            "jpg"
        }
    }

    public var uniformTypeIdentifier: String {
        switch self {
        case .heic:
            "public.heic"
        case .jpeg:
            "public.jpeg"
        }
    }
}

public struct OriginalCaptureRequest: Sendable {
    public let sessionID: CaptureSessionID
    public let captureSequence: Int64
    public let capturedAt: Date
    public let fileType: OriginalImageFileType
    public let encodedImage: Data

    public init(
        sessionID: CaptureSessionID,
        captureSequence: Int64,
        capturedAt: Date,
        fileType: OriginalImageFileType,
        encodedImage: Data,
    ) {
        self.sessionID = sessionID
        self.captureSequence = captureSequence
        self.capturedAt = capturedAt
        self.fileType = fileType
        self.encodedImage = encodedImage
    }
}

public struct OriginalCommitResult: Equatable, Sendable {
    public let page: CapturedPage
    public let artifact: ArtifactMetadata

    public init(page: CapturedPage, artifact: ArtifactMetadata) {
        self.page = page
        self.artifact = artifact
    }
}

public struct LibrarySummary: Equatable, Sendable {
    public let sessionCount: Int
    public let pageCount: Int
    public let artifactCount: Int
    public let pendingCommitCount: Int

    public init(
        sessionCount: Int,
        pageCount: Int,
        artifactCount: Int,
        pendingCommitCount: Int,
    ) {
        self.sessionCount = sessionCount
        self.pageCount = pageCount
        self.artifactCount = artifactCount
        self.pendingCommitCount = pendingCommitCount
    }
}

public enum RecoveryIssueCode: String, Codable, Sendable {
    case committedArtifactMismatch
    case committedArtifactMissing
    case missingStagingAndFinalFiles
    case stagingFileMismatch
    case finalFileMismatch
    case recoveryCommitFailed
}

public struct RecoveryIssue: Codable, Equatable, Identifiable, Sendable {
    public var id: String {
        "\(commitGroupID?.description ?? "committed")/\(artifactID)"
    }

    public let commitGroupID: CommitGroupID?
    public let artifactID: ArtifactID
    public let code: RecoveryIssueCode
    public let detail: String

    public init(
        commitGroupID: CommitGroupID? = nil,
        artifactID: ArtifactID,
        code: RecoveryIssueCode,
        detail: String,
    ) {
        self.commitGroupID = commitGroupID
        self.artifactID = artifactID
        self.code = code
        self.detail = detail
    }
}

public struct QuarantinedFile: Equatable, Identifiable, Sendable {
    public var id: String {
        recoveryRelativePath
    }

    public let sourceRelativePath: String
    public let recoveryRelativePath: String

    public init(
        sourceRelativePath: String,
        recoveryRelativePath: String,
    ) {
        self.sourceRelativePath = sourceRelativePath
        self.recoveryRelativePath = recoveryRelativePath
    }
}

public struct RecoveryReport: Equatable, Sendable {
    public let recoveredCommitCount: Int
    public let quarantinedFiles: [QuarantinedFile]
    public let issues: [RecoveryIssue]

    public init(
        recoveredCommitCount: Int,
        quarantinedFiles: [QuarantinedFile] = [],
        issues: [RecoveryIssue],
    ) {
        self.recoveredCommitCount = recoveredCommitCount
        self.quarantinedFiles = quarantinedFiles
        self.issues = issues
    }
}

public struct LibraryStartupSnapshot: Equatable, Sendable {
    public let rootURL: URL
    public let summary: LibrarySummary
    public let recoveryReport: RecoveryReport

    public init(
        rootURL: URL,
        summary: LibrarySummary,
        recoveryReport: RecoveryReport,
    ) {
        self.rootURL = rootURL
        self.summary = summary
        self.recoveryReport = recoveryReport
    }
}
