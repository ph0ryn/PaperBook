import Foundation

/// A single immutable output produced from an already persisted artifact.
///
/// The request deliberately carries encoded bytes rather than a framework image
/// type. Processors can therefore run outside the persistence actor and the
/// artifact store only owns the durable commit protocol.
public struct DerivedArtifactRequest: Sendable {
    public let pageID: PageID
    public let inputArtifactID: ArtifactID
    public let kind: ArtifactKind
    public let outputRole: String
    public let fileExtension: String
    public let uniformTypeIdentifier: String
    public let encodedData: Data
    public let createdAt: Date
    public let producerJobID: JobID?
    public let qualityState: ArtifactQualityState

    public init(
        pageID: PageID,
        inputArtifactID: ArtifactID,
        kind: ArtifactKind,
        outputRole: String,
        fileExtension: String,
        uniformTypeIdentifier: String,
        encodedData: Data,
        createdAt: Date = Date(),
        producerJobID: JobID? = nil,
        qualityState: ArtifactQualityState = .accepted,
    ) {
        self.pageID = pageID
        self.inputArtifactID = inputArtifactID
        self.kind = kind
        self.outputRole = outputRole
        self.fileExtension = fileExtension
        self.uniformTypeIdentifier = uniformTypeIdentifier
        self.encodedData = encodedData
        self.createdAt = createdAt
        self.producerJobID = producerJobID
        self.qualityState = qualityState
    }
}

public struct DerivedArtifactCommitResult: Equatable, Sendable {
    public let artifact: ArtifactMetadata
    public let inputArtifactID: ArtifactID

    public init(artifact: ArtifactMetadata, inputArtifactID: ArtifactID) {
        self.artifact = artifact
        self.inputArtifactID = inputArtifactID
    }
}
