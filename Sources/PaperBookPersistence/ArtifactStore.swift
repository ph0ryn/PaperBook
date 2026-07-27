import Foundation
import PaperBook

/// Durable commit boundary for immutable artifacts produced after capture.
///
/// Processing is intentionally outside this actor. The actor only performs
/// bounded file I/O and the SQLite journal/transaction sequence, so capture can
/// continue while a previous page is being corrected.
public actor ArtifactStore: DerivedArtifactCommitting {
    private let fileStore: ArtifactFileStore
    private let repository: GRDBLibraryRepository

    public init(
        paths: PaperBookLibraryPaths,
        repository: GRDBLibraryRepository,
    ) throws {
        try paths.prepareDirectories()
        fileStore = ArtifactFileStore(paths: paths)
        self.repository = repository
    }

    init(
        paths: PaperBookLibraryPaths,
        repository: GRDBLibraryRepository,
        fileStore: ArtifactFileStore,
    ) throws {
        try paths.prepareDirectories()
        self.fileStore = fileStore
        self.repository = repository
    }

    public func commit(
        _ request: DerivedArtifactRequest,
    ) async throws -> DerivedArtifactCommitResult {
        try await commitDerived(request)
    }

    public func commitDerived(
        _ request: DerivedArtifactRequest,
    ) async throws -> DerivedArtifactCommitResult {
        try validate(request)

        guard let inputArtifact = try await repository.artifact(
            id: request.inputArtifactID,
        ) else {
            throw PaperBookPersistenceError.inputArtifactNotFound
        }
        guard inputArtifact.pageID == request.pageID else {
            throw PaperBookPersistenceError.inputArtifactPageMismatch
        }
        guard let page = try await repository.page(id: request.pageID) else {
            throw PaperBookPersistenceError.pageNotFound
        }

        let artifactID = ArtifactID()
        let fileName = "\(artifactID).\(request.fileExtension.lowercased())"
        let commit = PendingDerivedCommit(
            commitGroupID: CommitGroupID(),
            artifactID: artifactID,
            sessionID: page.sessionID,
            pageID: page.id,
            captureSequence: page.captureSequence,
            capturedAt: page.capturedAt.databasePrecision,
            stagingRelativePath: "Staging/\(fileName)",
            finalRelativePath: "Artifacts/\(directoryName(for: request.kind))/\(fileName)",
            sha256: ArtifactFileVerifier.sha256(request.encodedData),
            byteCount: Int64(request.encodedData.count),
            uniformTypeIdentifier: request.uniformTypeIdentifier,
            createdAt: request.createdAt.databasePrecision,
            kind: request.kind,
            outputRole: request.outputRole,
            producerJobID: request.producerJobID,
            qualityState: request.qualityState,
        )

        let stagingURL = try fileStore.url(forRelativePath: commit.stagingRelativePath)
        let finalURL = try fileStore.url(forRelativePath: commit.finalRelativePath)
        try await repository.reserveDerivedCommit(commit)

        do {
            try fileStore.writeNewFile(request.encodedData, to: stagingURL)
            try fileStore.verifyFile(at: stagingURL, against: commit)
            try fileStore.publish(stagingURL: stagingURL, finalURL: finalURL)
            try fileStore.verifyFile(at: finalURL, against: commit)

            let artifact = try await repository.completeDerivedCommit(commit)
            return DerivedArtifactCommitResult(
                artifact: artifact,
                inputArtifactID: request.inputArtifactID,
            )
        } catch {
            let persistenceError = (error as? PaperBookPersistenceError)
                ?? .storageFailure(String(describing: error))

            do {
                try await releaseFailedReservationIfSafe(
                    commit,
                    stagingURL: stagingURL,
                    finalURL: finalURL,
                )
            } catch {
                throw PaperBookPersistenceError.storageFailure(
                    "The derived artifact write failed and its reservation could "
                        + "not be safely released: \(error)",
                )
            }
            throw persistenceError
        }
    }

    /// Replays derived pending rows after an interruption. This method does not
    /// delete an unverified file; mismatches remain visible in the recovery
    /// report and can be inspected or quarantined by the library recovery flow.
    public func reconcilePendingCommits() async throws -> RecoveryReport {
        let pendingCommits = try await repository.pendingDerivedCommits()
        var recoveredCommitCount = 0
        var quarantinedFiles: [QuarantinedFile] = []
        var issues: [RecoveryIssue] = []

        for commit in pendingCommits {
            do {
                let stagingURL = try fileStore.url(
                    forRelativePath: commit.stagingRelativePath,
                )
                let finalURL = try fileStore.url(
                    forRelativePath: commit.finalRelativePath,
                )
                let stagingExists = FileManager.default.fileExists(
                    atPath: stagingURL.path,
                )

                if FileManager.default.fileExists(atPath: finalURL.path) {
                    if fileStore.fileMatchesCommit(at: finalURL, commit: commit) {
                        if stagingExists {
                            try quarantinedFiles.append(
                                fileStore.quarantineFile(
                                    at: stagingURL,
                                    artifactID: commit.artifactID,
                                    label: "derived-staging",
                                ),
                            )
                        }
                        _ = try await repository.completeDerivedCommit(commit)
                        recoveredCommitCount += 1
                    } else {
                        issues.append(
                            RecoveryIssue(
                                commitGroupID: commit.commitGroupID,
                                artifactID: commit.artifactID,
                                code: .finalFileMismatch,
                                detail: "The derived final file does not match its recorded hash and size.",
                            ),
                        )
                    }
                    continue
                }

                guard stagingExists else {
                    issues.append(
                        RecoveryIssue(
                            commitGroupID: commit.commitGroupID,
                            artifactID: commit.artifactID,
                            code: .missingStagingAndFinalFiles,
                            detail: "Neither the derived staging file nor the final file exists.",
                        ),
                    )
                    continue
                }
                guard fileStore.fileMatchesCommit(at: stagingURL, commit: commit) else {
                    issues.append(
                        RecoveryIssue(
                            commitGroupID: commit.commitGroupID,
                            artifactID: commit.artifactID,
                            code: .stagingFileMismatch,
                            detail: "The derived staging file does not match its recorded hash and size.",
                        ),
                    )
                    continue
                }

                try fileStore.publish(stagingURL: stagingURL, finalURL: finalURL)
                try fileStore.verifyFile(at: finalURL, against: commit)
                _ = try await repository.completeDerivedCommit(commit)
                recoveredCommitCount += 1
            } catch {
                issues.append(
                    RecoveryIssue(
                        commitGroupID: commit.commitGroupID,
                        artifactID: commit.artifactID,
                        code: .recoveryCommitFailed,
                        detail: String(describing: error),
                    ),
                )
            }
        }

        return RecoveryReport(
            recoveredCommitCount: recoveredCommitCount,
            quarantinedFiles: quarantinedFiles,
            issues: issues,
        )
    }

    public func data(for artifact: ArtifactMetadata) throws -> Data {
        let url = try fileStore.url(forRelativePath: artifact.relativePath)
        guard fileStore.fileMatchesCommit(
            at: url,
            byteCount: artifact.byteCount,
            sha256: artifact.sha256,
        ) else {
            throw PaperBookPersistenceError.fileVerificationFailed(
                "The artifact does not match its recorded hash and size.",
            )
        }
        do {
            return try Data(contentsOf: url, options: .mappedIfSafe)
        } catch {
            throw PaperBookPersistenceError.storageFailure(
                "Could not read artifact \(artifact.id): \(error)",
            )
        }
    }

    private func validate(_ request: DerivedArtifactRequest) throws {
        guard request.kind != .original else {
            throw PaperBookPersistenceError.invalidArtifactKind(request.kind)
        }
        guard !request.outputRole.isEmpty else {
            throw PaperBookPersistenceError.invalidArtifactOutputRole
        }
        guard !request.encodedData.isEmpty else {
            throw PaperBookPersistenceError.emptyDerivedData
        }

        let fileExtension = request.fileExtension.lowercased()
        guard
            !fileExtension.isEmpty,
            fileExtension.count <= 12,
            fileExtension.unicodeScalars.allSatisfy({
                CharacterSet.alphanumerics.contains($0)
            })
        else {
            throw PaperBookPersistenceError.invalidArtifactFileExtension(
                request.fileExtension,
            )
        }
        guard !request.uniformTypeIdentifier.isEmpty else {
            throw PaperBookPersistenceError.storageFailure(
                "The derived artifact uniform type identifier is empty.",
            )
        }
    }

    private func releaseFailedReservationIfSafe(
        _ commit: PendingDerivedCommit,
        stagingURL: URL,
        finalURL: URL,
    ) async throws {
        guard !FileManager.default.fileExists(atPath: finalURL.path) else {
            return
        }

        if FileManager.default.fileExists(atPath: stagingURL.path) {
            guard !fileStore.fileMatchesCommit(at: stagingURL, commit: commit) else {
                return
            }
            _ = try fileStore.quarantineFile(
                at: stagingURL,
                artifactID: commit.artifactID,
                label: "failed-derived-staging",
            )
        }
        try await repository.cancelPendingDerivedCommit(commit)
    }

    private func directoryName(for kind: ArtifactKind) -> String {
        switch kind {
        case .documentDetection:
            "Detection"
        case .segmentationMask:
            "Masks"
        case .documentGeometry:
            "Geometry"
        case .correctedImage:
            "Corrected"
        case .ocrDocument:
            "OCR"
        case .markdown, .markdownSourceMap:
            "Markdown"
        case .original:
            "Originals"
        }
    }
}

public typealias DerivedArtifactStore = ArtifactStore
