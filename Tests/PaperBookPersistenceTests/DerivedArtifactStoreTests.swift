import Foundation
import PaperBook
@testable import PaperBookPersistence
import Testing

@Test func `derived artifact uses the durable protocol and preserves original`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    let session = try await repository.createSession()
    let originalStore = try OriginalArtifactStore(paths: paths, repository: repository)
    let originalBytes = Data("immutable-original".utf8)
    let original = try await originalStore.commitOriginal(
        OriginalCaptureRequest(
            sessionID: session.id,
            captureSequence: 0,
            capturedAt: Date(timeIntervalSince1970: 100),
            fileType: .jpeg,
            encodedImage: originalBytes,
        ),
    )
    let derivedStore = try DerivedArtifactStore(paths: paths, repository: repository)
    let correctedBytes = Data("corrected-jpeg".utf8)

    let result = try await derivedStore.commitDerived(
        DerivedArtifactRequest(
            pageID: original.page.id,
            inputArtifactID: original.artifact.id,
            kind: .correctedImage,
            outputRole: "corrected",
            fileExtension: "jpg",
            uniformTypeIdentifier: "public.jpeg",
            encodedData: correctedBytes,
            createdAt: Date(timeIntervalSince1970: 200),
        ),
    )

    let originalURL = try paths.url(forRelativePath: original.artifact.relativePath)
    let correctedURL = try paths.url(forRelativePath: result.artifact.relativePath)
    #expect(try Data(contentsOf: originalURL) == originalBytes)
    #expect(try Data(contentsOf: correctedURL) == correctedBytes)
    #expect(result.artifact.pageID == original.page.id)
    #expect(result.artifact.kind == .correctedImage)
    #expect(result.artifact.outputRole == "corrected")
    #expect(result.artifact.uniformTypeIdentifier == "public.jpeg")
    #expect(result.inputArtifactID == original.artifact.id)
    #expect(try await repository.summary().pendingCommitCount == 0)
    #expect(try await repository.summary().artifactCount == 2)
}

@Test func `derived artifact rejects invalid input without creating a pending row`() async throws {
    let paths = temporaryLibraryPaths()
    defer {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
    let session = try await repository.createSession()
    let originalStore = try OriginalArtifactStore(paths: paths, repository: repository)
    let original = try await originalStore.commitOriginal(
        OriginalCaptureRequest(
            sessionID: session.id,
            captureSequence: 0,
            capturedAt: Date(),
            fileType: .jpeg,
            encodedImage: Data("original".utf8),
        ),
    )
    let derivedStore = try DerivedArtifactStore(paths: paths, repository: repository)

    do {
        _ = try await derivedStore.commitDerived(
            DerivedArtifactRequest(
                pageID: original.page.id,
                inputArtifactID: original.artifact.id,
                kind: .correctedImage,
                outputRole: "corrected",
                fileExtension: "jpg",
                uniformTypeIdentifier: "public.jpeg",
                encodedData: Data(),
            ),
        )
        Issue.record("An empty derived artifact unexpectedly committed.")
    } catch let error as PaperBookPersistenceError {
        #expect(error == .emptyDerivedData)
    }

    #expect(try await repository.summary().pendingCommitCount == 0)
    #expect(try await repository.summary().artifactCount == 1)
}
