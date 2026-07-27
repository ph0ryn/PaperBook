import Foundation

public protocol LibraryRepository: Sendable {
    func createSession(
        id: CaptureSessionID,
        startedAt: Date,
    ) async throws -> CaptureSession

    func session(id: CaptureSessionID) async throws -> CaptureSession?
    func pages(sessionID: CaptureSessionID) async throws -> [CapturedPage]
    func page(id: PageID) async throws -> CapturedPage?
    func artifact(id: ArtifactID) async throws -> ArtifactMetadata?
    func summary() async throws -> LibrarySummary
}

public protocol OriginalArtifactCommitting: Sendable {
    func commitOriginal(
        _ request: OriginalCaptureRequest,
    ) async throws -> OriginalCommitResult
}

public protocol DerivedArtifactCommitting: Sendable {
    func commitDerived(
        _ request: DerivedArtifactRequest,
    ) async throws -> DerivedArtifactCommitResult
}
