import CryptoKit
import Foundation
import PaperBook
@testable import PaperBookPersistence

func temporaryLibraryPaths() -> PaperBookLibraryPaths {
    PaperBookLibraryPaths(
        rootURL: FileManager.default.temporaryDirectory.appending(
            path: "PaperBookTests-\(UUID().uuidString)",
            directoryHint: .isDirectory,
        ),
    )
}

func pendingCommit(
    sessionID: CaptureSessionID,
    captureSequence: Int64,
    encodedImage: Data,
) -> PendingOriginalCommit {
    let artifactID = ArtifactID()
    let fileName = "\(artifactID).jpg"

    return PendingOriginalCommit(
        commitGroupID: CommitGroupID(),
        artifactID: artifactID,
        sessionID: sessionID,
        pageID: PageID(),
        captureSequence: captureSequence,
        capturedAt: Date(timeIntervalSince1970: 2000),
        stagingRelativePath: "Staging/\(fileName)",
        finalRelativePath: "Artifacts/Originals/\(fileName)",
        sha256: sha256(encodedImage),
        byteCount: Int64(encodedImage.count),
        uniformTypeIdentifier: "public.jpeg",
        createdAt: Date(timeIntervalSince1970: 2000),
    )
}

func sha256(_ data: Data) -> String {
    SHA256.hash(data: data)
        .map { String(format: "%02x", $0) }
        .joined()
}
