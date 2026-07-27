import Foundation
import PaperBook
import PaperBookPersistence
import PaperBookVision

actor LibraryRuntime {
    private var repository: GRDBLibraryRepository?
    private var artifactStore: OriginalArtifactStore?
    private var derivedArtifactStore: ArtifactStore?
    private var correctionProcessor: DocumentCorrectionProcessor?
    private var captureSession: CaptureSession?

    func start() async throws -> LibraryStartupSnapshot {
        let paths = try PaperBookLibraryPaths.applicationSupport()
        let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
        let artifactStore = try OriginalArtifactStore(
            paths: paths,
            repository: repository,
        )
        let derivedArtifactStore = try ArtifactStore(
            paths: paths,
            repository: repository,
        )
        let correctionProcessor = try DocumentCorrectionProcessor()
        let originalRecoveryReport = try await artifactStore.reconcileLibrary()
        let derivedRecoveryReport =
            try await derivedArtifactStore.reconcilePendingCommits()
        let recoveryReport = RecoveryReport(
            recoveredCommitCount:
            originalRecoveryReport.recoveredCommitCount
                + derivedRecoveryReport.recoveredCommitCount,
            quarantinedFiles:
            originalRecoveryReport.quarantinedFiles
                + derivedRecoveryReport.quarantinedFiles,
            issues:
            originalRecoveryReport.issues
                + derivedRecoveryReport.issues,
        )
        let summary = try await repository.summary()

        self.repository = repository
        self.artifactStore = artifactStore
        self.derivedArtifactStore = derivedArtifactStore
        self.correctionProcessor = correctionProcessor

        return LibraryStartupSnapshot(
            rootURL: paths.rootURL,
            summary: summary,
            recoveryReport: recoveryReport,
        )
    }

    func beginCaptureSession() async throws -> CaptureSession {
        if let captureSession {
            return captureSession
        }
        guard let repository else {
            throw LibraryRuntimeError.notReady
        }

        let session = try await repository.createSession()
        captureSession = session
        return session
    }

    func commitOriginal(
        _ request: OriginalCaptureRequest,
    ) async throws -> OriginalCommitResult {
        guard let artifactStore else {
            throw LibraryRuntimeError.notReady
        }
        return try await artifactStore.commitOriginal(request)
    }

    func createCorrectedImage(
        from original: OriginalCommitResult,
        originalData: Data,
    ) async throws -> DerivedArtifactCommitResult {
        guard
            let derivedArtifactStore,
            let correctionProcessor
        else {
            throw LibraryRuntimeError.notReady
        }

        let corrected = try await correctionProcessor.process(
            originalData: originalData,
        )
        return try await derivedArtifactStore.commitDerived(
            DerivedArtifactRequest(
                pageID: original.page.id,
                inputArtifactID: original.artifact.id,
                kind: .correctedImage,
                outputRole: "corrected",
                fileExtension: "jpg",
                uniformTypeIdentifier: "public.jpeg",
                encodedData: corrected.encodedJPEG,
                qualityState: corrected.qualityState,
            ),
        )
    }

    func summary() async throws -> LibrarySummary {
        guard let repository else {
            throw LibraryRuntimeError.notReady
        }
        return try await repository.summary()
    }
}

private enum LibraryRuntimeError: LocalizedError {
    case notReady

    var errorDescription: String? {
        "The local library is not ready for capture."
    }
}
