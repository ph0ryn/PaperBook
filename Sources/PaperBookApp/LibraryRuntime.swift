import Foundation
import PaperBook
import PaperBookPersistence

actor LibraryRuntime {
    private var repository: GRDBLibraryRepository?
    private var artifactStore: OriginalArtifactStore?
    private var singlePageCaptureSession: CaptureSession?

    func start() async throws -> LibraryStartupSnapshot {
        let paths = try PaperBookLibraryPaths.applicationSupport()
        let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
        let artifactStore = try OriginalArtifactStore(
            paths: paths,
            repository: repository,
        )
        let recoveryReport = try await artifactStore.reconcileLibrary()
        let summary = try await repository.summary()

        self.repository = repository
        self.artifactStore = artifactStore

        return LibraryStartupSnapshot(
            rootURL: paths.rootURL,
            summary: summary,
            recoveryReport: recoveryReport,
        )
    }

    func beginSinglePageCaptureSession() async throws -> CaptureSession {
        if let singlePageCaptureSession {
            return singlePageCaptureSession
        }
        guard let repository else {
            throw LibraryRuntimeError.notReady
        }

        let session = try await repository.createSession()
        singlePageCaptureSession = session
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
