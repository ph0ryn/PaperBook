import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import PaperBook
import PaperBookCamera
import PaperBookPersistence
import PaperBookVision
import Testing
import UniformTypeIdentifiers

struct AutomaticCaptureIntegrationTests {
    @Test func `one ready page becomes durable before waiting for change`() async throws {
        let paths = temporaryIntegrationLibraryPaths()
        defer {
            try? FileManager.default.removeItem(at: paths.rootURL)
        }

        let repository = try GRDBLibraryRepository(
            databaseURL: paths.databaseURL,
        )
        let session = try await repository.createSession(
            startedAt: Date(timeIntervalSince1970: 1000),
        )
        let store = try OriginalArtifactStore(
            paths: paths,
            repository: repository,
        )
        var (machine, generation) = try await captureRequestedMachine()

        let encodedJPEG = try generatedJPEG()
        let imageSource = try #require(
            CGImageSourceCreateWithData(encodedJPEG as CFData, nil),
        )
        #expect(CGImageSourceGetCount(imageSource) == 1)
        #expect(
            CGImageSourceGetType(imageSource) as String?
                == UTType.jpeg.identifier,
        )

        let photo = CameraCapturedPhoto(
            encodedImage: encodedJPEG,
            fileType: .jpeg,
            capturedAt: Date(timeIntervalSince1970: 2000),
        )
        machine.handle(.photoCaptured(generation: generation))
        #expect(machine.state == .savingOriginal)

        let commitResult = try await store.commitOriginal(
            OriginalCaptureRequest(
                sessionID: session.id,
                captureSequence: 0,
                capturedAt: photo.capturedAt,
                fileType: photo.fileType,
                encodedImage: photo.encodedImage,
            ),
        )
        #expect(machine.state == .savingOriginal)

        machine.handle(.durableCommitSucceeded(generation: generation))
        #expect(machine.state == .waitingForChange)

        try await repository.close()

        try await verifyDurableOriginal(
            paths: paths,
            session: session,
            commitResult: commitResult,
            encodedJPEG: encodedJPEG,
        )
    }

    @Test func `store failure remains incomplete and does not rearm`() async throws {
        let paths = temporaryIntegrationLibraryPaths()
        defer {
            try? FileManager.default.removeItem(at: paths.rootURL)
        }

        let repository = try GRDBLibraryRepository(
            databaseURL: paths.databaseURL,
        )
        let store = try OriginalArtifactStore(
            paths: paths,
            repository: repository,
        )
        var (machine, generation) = try await captureRequestedMachine()
        let encodedJPEG = try generatedJPEG()

        machine.handle(.photoCaptured(generation: generation))
        #expect(machine.state == .savingOriginal)

        do {
            _ = try await store.commitOriginal(
                OriginalCaptureRequest(
                    sessionID: CaptureSessionID(),
                    captureSequence: 0,
                    capturedAt: Date(timeIntervalSince1970: 2000),
                    fileType: .jpeg,
                    encodedImage: encodedJPEG,
                ),
            )
            Issue.record("Expected a missing session to reject the commit.")
        } catch let error as PaperBookPersistenceError {
            #expect(error == .sessionNotFound)
        }

        machine.handle(
            .durableCommitFailed(
                generation: generation,
                detail: "The original was not committed.",
            ),
        )
        #expect(machine.state == .storagePaused)
        #expect(
            machine.handle(
                analysisEvent(
                    generation: generation,
                    time: 1300,
                    result: .noDocument,
                ),
            ) == nil,
        )
        #expect(machine.state == .storagePaused)

        let summary = try await repository.summary()
        #expect(summary.sessionCount == 0)
        #expect(summary.pageCount == 0)
        #expect(summary.artifactCount == 0)
        #expect(summary.pendingCommitCount == 0)
        try await repository.close()
    }
}

private func captureRequestedMachine() async throws -> (
    machine: LiveCaptureStateMachine,
    generation: UInt64,
) {
    let parameters = try integrationParameters()
    let analyzer = LiveCaptureAnalyzer(parameters: parameters)
    let previewImage = try syntheticDocumentImage()
    var machine = LiveCaptureStateMachine(parameters: parameters)
    machine.handle(.start)
    let generation = machine.currentGeneration

    let firstResult = try await analyzer.analyze(previewImage)
    guard case let .adjusting(_, firstReasons) = firstResult else {
        throw IntegrationFixtureError.unexpectedVisionState
    }
    #expect(firstReasons == [.insufficientHistory])
    #expect(
        machine.handle(
            analysisEvent(
                generation: generation,
                time: 1000,
                result: firstResult,
            ),
        ) == nil,
    )

    let secondResult = try await analyzer.analyze(previewImage)
    guard case .ready = secondResult else {
        throw IntegrationFixtureError.unexpectedVisionState
    }
    #expect(
        machine.handle(
            analysisEvent(
                generation: generation,
                time: 1100,
                result: secondResult,
            ),
        ) == nil,
    )

    let thirdResult = try await analyzer.analyze(previewImage)
    guard case .ready = thirdResult else {
        throw IntegrationFixtureError.unexpectedVisionState
    }
    #expect(
        machine.handle(
            analysisEvent(
                generation: generation,
                time: 1200,
                result: thirdResult,
            ),
        ) == .captureOriginal(generation: generation),
    )
    #expect(machine.state == .captureRequested)
    return (machine, generation)
}

private func verifyDurableOriginal(
    paths: PaperBookLibraryPaths,
    session: CaptureSession,
    commitResult: OriginalCommitResult,
    encodedJPEG: Data,
) async throws {
    let artifactURL = paths.rootURL.appending(
        path: commitResult.artifact.relativePath,
        directoryHint: .notDirectory,
    )
    let reopenedRepository = try GRDBLibraryRepository(
        databaseURL: paths.databaseURL,
    )
    let summary = try await reopenedRepository.summary()
    let pages = try await reopenedRepository.pages(sessionID: session.id)
    let artifact = try await reopenedRepository.artifact(
        id: commitResult.artifact.id,
    )

    #expect(summary.sessionCount == 1)
    #expect(summary.pageCount == 1)
    #expect(summary.artifactCount == 1)
    #expect(summary.pendingCommitCount == 0)
    #expect(pages == [commitResult.page])
    #expect(artifact == commitResult.artifact)
    #expect(commitResult.page.captureSequence == 0)
    #expect(commitResult.artifact.kind == .original)
    #expect(commitResult.artifact.uniformTypeIdentifier == "public.jpeg")
    #expect(commitResult.artifact.byteCount == Int64(encodedJPEG.count))
    #expect(commitResult.artifact.sha256 == integrationSHA256(encodedJPEG))
    #expect(FileManager.default.fileExists(atPath: artifactURL.path))
    #expect(try Data(contentsOf: artifactURL) == encodedJPEG)

    try await reopenedRepository.close()
}

private func temporaryIntegrationLibraryPaths() -> PaperBookLibraryPaths {
    PaperBookLibraryPaths(
        rootURL: FileManager.default.temporaryDirectory.appending(
            path: "PaperBookIntegrationTests-\(UUID().uuidString)",
            directoryHint: .isDirectory,
        ),
    )
}

private func integrationSHA256(_ data: Data) -> String {
    SHA256.hash(data: data)
        .map { String(format: "%02x", $0) }
        .joined()
}

private func analysisEvent(
    generation: UInt64,
    time: UInt64,
    result: LiveCaptureAnalysisResult,
) -> LiveCaptureEvent {
    .analysis(
        LiveCaptureAnalysisSample(
            generation: generation,
            observedAtMilliseconds: time,
            result: result,
        ),
    )
}

private func integrationParameters() throws -> LiveCaptureProcessingParameters {
    try LiveCaptureProcessingParameters(
        profileID: "paperbook.live-capture.integration-test.v1",
        analysisIntervalMilliseconds: 100,
        minimumDocumentAreaRatio: 0.05,
        minimumSharpness: 0,
        minimumMeanLuminance: 0,
        maximumMeanLuminance: 1,
        maximumClippedHighlightRatio: 1,
        maximumCrushedShadowRatio: 1,
        maximumCornerMotion: 0.05,
        maximumAreaChangeRatio: 0.05,
        minimumIntersectionOverUnion: 0.9,
        minimumConsecutiveQualifyingSamples: 2,
        minimumStableDurationMilliseconds: 100,
    )
}

private func syntheticDocumentImage() throws -> CGImage {
    guard let context = CGContext(
        data: nil,
        width: 640,
        height: 480,
        bitsPerComponent: 8,
        bytesPerRow: 640 * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
    ) else {
        throw IntegrationFixtureError.couldNotCreateContext
    }

    context.setFillColor(
        CGColor(red: 0.12, green: 0.12, blue: 0.12, alpha: 1),
    )
    context.fill(CGRect(x: 0, y: 0, width: 640, height: 480))

    let documentRect = CGRect(x: 100, y: 60, width: 440, height: 360)
    context.setFillColor(
        CGColor(red: 0.78, green: 0.78, blue: 0.75, alpha: 1),
    )
    context.fill(documentRect)
    context.setStrokeColor(
        CGColor(red: 0.05, green: 0.05, blue: 0.05, alpha: 1),
    )
    context.setLineWidth(6)
    context.stroke(documentRect)

    context.setLineWidth(4)
    for row in 0 ..< 10 {
        let rowPosition = 100 + (row * 28)
        context.move(to: CGPoint(x: 145, y: rowPosition))
        context.addLine(to: CGPoint(x: 495, y: rowPosition))
        context.strokePath()
    }

    guard let image = context.makeImage() else {
        throw IntegrationFixtureError.couldNotCreateImage
    }
    return image
}

private func generatedJPEG() throws -> Data {
    let width = 4
    let height = 4
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let context = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
    ) else {
        throw IntegrationFixtureError.couldNotCreateContext
    }

    context.setFillColor(
        red: 0.95,
        green: 0.95,
        blue: 0.9,
        alpha: 1,
    )
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    guard let image = context.makeImage() else {
        throw IntegrationFixtureError.couldNotCreateImage
    }

    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(
        data,
        UTType.jpeg.identifier as CFString,
        1,
        nil,
    ) else {
        throw IntegrationFixtureError.couldNotCreateDestination
    }
    CGImageDestinationAddImage(
        destination,
        image,
        [
            kCGImageDestinationLossyCompressionQuality: 0.9,
        ] as CFDictionary,
    )
    guard CGImageDestinationFinalize(destination) else {
        throw IntegrationFixtureError.couldNotFinalize
    }
    return data as Data
}

private enum IntegrationFixtureError: Error {
    case couldNotCreateContext
    case couldNotCreateImage
    case couldNotCreateDestination
    case couldNotFinalize
    case unexpectedVisionState
}
