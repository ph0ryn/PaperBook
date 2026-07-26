import Foundation
import PaperBook

public actor OriginalArtifactStore: OriginalArtifactCommitting {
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

    public func commitOriginal(
        _ request: OriginalCaptureRequest,
    ) async throws -> OriginalCommitResult {
        guard request.captureSequence >= 0 else {
            throw PaperBookPersistenceError.invalidCaptureSequence(
                request.captureSequence,
            )
        }
        guard !request.encodedImage.isEmpty else {
            throw PaperBookPersistenceError.emptyOriginalData
        }

        let artifactID = ArtifactID()
        let fileName = "\(artifactID).\(request.fileType.fileExtension)"
        let commit = PendingOriginalCommit(
            commitGroupID: CommitGroupID(),
            artifactID: artifactID,
            sessionID: request.sessionID,
            pageID: PageID(),
            captureSequence: request.captureSequence,
            capturedAt: request.capturedAt.databasePrecision,
            stagingRelativePath: "Staging/\(fileName)",
            finalRelativePath: "Artifacts/Originals/\(fileName)",
            sha256: ArtifactFileVerifier.sha256(request.encodedImage),
            byteCount: Int64(request.encodedImage.count),
            uniformTypeIdentifier: request.fileType.uniformTypeIdentifier,
            createdAt: Date().databasePrecision,
        )

        let stagingURL = try fileStore.url(forRelativePath: commit.stagingRelativePath)
        let finalURL = try fileStore.url(forRelativePath: commit.finalRelativePath)
        try await repository.reserveOriginalCommit(commit)

        do {
            try fileStore.writeNewFile(request.encodedImage, to: stagingURL)
            try fileStore.verifyFile(at: stagingURL, against: commit)
            try fileStore.publish(stagingURL: stagingURL, finalURL: finalURL)
            try fileStore.verifyFile(at: finalURL, against: commit)

            return try await repository.completeOriginalCommit(commit)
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
                    "The original write failed and its reservation could not be "
                        + "safely released: \(error)",
                )
            }

            throw persistenceError
        }
    }

    public func reconcilePendingCommits() async throws -> RecoveryReport {
        let pendingCommits = try await repository.pendingOriginalCommits()
        var recoveredCommitCount = 0
        var quarantinedFiles: [QuarantinedFile] = []
        var issues: [RecoveryIssue] = []

        for commit in pendingCommits {
            switch await reconcile(commit) {
            case let .recovered(commitQuarantinedFiles):
                recoveredCommitCount += 1
                quarantinedFiles.append(contentsOf: commitQuarantinedFiles)
            case let .issue(issue):
                issues.append(issue)
            }
        }

        return RecoveryReport(
            recoveredCommitCount: recoveredCommitCount,
            quarantinedFiles: quarantinedFiles,
            issues: issues,
        )
    }

    public func reconcileLibrary() async throws -> RecoveryReport {
        let pendingReport = try await reconcilePendingCommits()
        let committedArtifactIssues = try await verifyCommittedArtifacts()
        let referencedRelativePaths = try await repository.referencedArtifactPaths()
        let quarantinedFiles = try fileStore.quarantineUntrackedFiles(
            referencedRelativePaths: referencedRelativePaths,
        )

        return RecoveryReport(
            recoveredCommitCount: pendingReport.recoveredCommitCount,
            quarantinedFiles: pendingReport.quarantinedFiles + quarantinedFiles,
            issues: pendingReport.issues + committedArtifactIssues,
        )
    }

    private func releaseFailedReservationIfSafe(
        _ commit: PendingOriginalCommit,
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
                label: "failed-staging",
            )
        }

        try await repository.cancelPendingOriginalCommit(commit)
    }

    private func reconcile(
        _ commit: PendingOriginalCommit,
    ) async -> PendingCommitRecoveryResult {
        do {
            let stagingURL = try fileStore.url(forRelativePath: commit.stagingRelativePath)
            let finalURL = try fileStore.url(forRelativePath: commit.finalRelativePath)
            let stagingExists = FileManager.default.fileExists(atPath: stagingURL.path)

            if FileManager.default.fileExists(atPath: finalURL.path) {
                return try await recoverPublishedCommit(
                    commit,
                    finalURL: finalURL,
                    stagingURL: stagingExists ? stagingURL : nil,
                )
            }

            if stagingExists {
                return try await recoverStagedCommit(
                    commit,
                    stagingURL: stagingURL,
                    finalURL: finalURL,
                )
            }

            return .issue(
                issue(
                    for: commit,
                    code: .missingStagingAndFinalFiles,
                    detail: "Neither the staging file nor the final file exists.",
                ),
            )
        } catch {
            return .issue(
                issue(
                    for: commit,
                    code: .recoveryCommitFailed,
                    detail: String(describing: error),
                ),
            )
        }
    }

    private func recoverPublishedCommit(
        _ commit: PendingOriginalCommit,
        finalURL: URL,
        stagingURL: URL?,
    ) async throws -> PendingCommitRecoveryResult {
        if fileStore.fileMatchesCommit(at: finalURL, commit: commit) {
            var quarantinedFiles: [QuarantinedFile] = []
            if let stagingURL {
                try quarantinedFiles.append(
                    fileStore.quarantineFile(
                        at: stagingURL,
                        artifactID: commit.artifactID,
                        label: "staging",
                    ),
                )
            }
            _ = try await repository.completeOriginalCommit(commit)
            return .recovered(quarantinedFiles)
        }

        if let stagingURL, fileStore.fileMatchesCommit(at: stagingURL, commit: commit) {
            let quarantinedFile = try fileStore.quarantineFile(
                at: finalURL,
                artifactID: commit.artifactID,
                label: "mismatched-final",
            )
            return try await recoverStagedCommit(
                commit,
                stagingURL: stagingURL,
                finalURL: finalURL,
            ).prepending(quarantinedFile)
        }

        return .issue(
            issue(
                for: commit,
                code: .finalFileMismatch,
                detail: "The final file does not match its recorded hash and size.",
            ),
        )
    }

    private func recoverStagedCommit(
        _ commit: PendingOriginalCommit,
        stagingURL: URL,
        finalURL: URL,
    ) async throws -> PendingCommitRecoveryResult {
        guard fileStore.fileMatchesCommit(at: stagingURL, commit: commit) else {
            return .issue(
                issue(
                    for: commit,
                    code: .stagingFileMismatch,
                    detail: "The staging file does not match its recorded hash and size.",
                ),
            )
        }

        try fileStore.publish(stagingURL: stagingURL, finalURL: finalURL)
        try fileStore.verifyFile(at: finalURL, against: commit)
        _ = try await repository.completeOriginalCommit(commit)
        return .recovered([])
    }

    private func verifyCommittedArtifacts() async throws -> [RecoveryIssue] {
        let artifacts = try await repository.artifacts()
        var issues: [RecoveryIssue] = []

        for artifact in artifacts {
            let issue = fileStore.verificationIssue(for: artifact)
            if let issue {
                try await repository.markArtifactNeedsReview(id: artifact.id)
                issues.append(issue)
            }
        }

        return issues
    }

    private func issue(
        for commit: PendingOriginalCommit,
        code: RecoveryIssueCode,
        detail: String,
    ) -> RecoveryIssue {
        RecoveryIssue(
            commitGroupID: commit.commitGroupID,
            artifactID: commit.artifactID,
            code: code,
            detail: detail,
        )
    }
}

private enum PendingCommitRecoveryResult {
    case recovered([QuarantinedFile])
    case issue(RecoveryIssue)

    func prepending(
        _ quarantinedFile: QuarantinedFile,
    ) -> PendingCommitRecoveryResult {
        switch self {
        case let .recovered(quarantinedFiles):
            .recovered([quarantinedFile] + quarantinedFiles)
        case .issue:
            self
        }
    }
}
