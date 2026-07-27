import CoreGraphics
import CoreImage
import PaperBook
import PaperBookVision
import Testing

struct LiveCaptureAnalyzerTests {
    @Test func `vision detects a synthetic document and becomes ready with history`() async throws {
        let analyzer = try LiveCaptureAnalyzer(parameters: permissiveParameters())
        let image = try syntheticDocumentImage()

        let firstResult = try await analyzer.analyze(image)
        let secondResult = try await analyzer.analyze(image)

        guard case let .adjusting(firstObservation, firstReasons) = firstResult else {
            Issue.record("The first detected document should establish temporal history.")
            return
        }
        #expect(firstReasons == [.insufficientHistory])
        #expect(firstObservation.metrics.documentAreaRatio > 0.1)

        guard case let .ready(secondObservation) = secondResult else {
            Issue.record("An unchanged second document observation should be ready.")
            return
        }
        #expect(secondObservation.metrics.cornerMotion == 0)
        #expect(secondObservation.metrics.areaChangeRatio == 0)
        #expect(secondObservation.metrics.intersectionOverUnion == 1)
    }

    @Test func `vision does not make a uniform frame capture ready`() async throws {
        let analyzer = try LiveCaptureAnalyzer(parameters: permissiveParameters())
        let image = try uniformImage()

        let result = try await analyzer.analyze(image)

        #expect(result == .noDocument)
    }

    @Test func `provisional profile accepts a clear stable document`() async throws {
        let analyzer = LiveCaptureAnalyzer(parameters: .provisional())
        let image = try syntheticDocumentImage()

        _ = try await analyzer.analyze(image)
        let result = try await analyzer.analyze(image)

        guard case .ready = result else {
            Issue.record("The provisional profile rejected a clear stable document: \(result)")
            return
        }
    }

    @Test func `provisional profile does not accept a blurred document`() async throws {
        let analyzer = LiveCaptureAnalyzer(parameters: .provisional())
        let image = try blurredImage(syntheticDocumentImage())

        _ = try await analyzer.analyze(image)
        let result = try await analyzer.analyze(image)

        switch result {
        case .noDocument:
            break
        case let .adjusting(_, reasons):
            #expect(reasons.contains(.insufficientSharpness))
        case .ready:
            Issue.record(
                "The provisional profile made a blurred document capture-ready: \(result)",
            )
        }
    }

    private func permissiveParameters() throws -> LiveCaptureProcessingParameters {
        try LiveCaptureProcessingParameters(
            profileID: "paperbook.live-capture.vision-test.v1",
            analysisIntervalMilliseconds: 1,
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
            minimumStableDurationMilliseconds: 1,
        )
    }

    private func syntheticDocumentImage() throws -> CGImage {
        let context = try imageContext()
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

        return try #require(context.makeImage())
    }

    private func uniformImage() throws -> CGImage {
        let context = try imageContext()
        context.setFillColor(
            CGColor(red: 0.45, green: 0.45, blue: 0.45, alpha: 1),
        )
        context.fill(CGRect(x: 0, y: 0, width: 640, height: 480))
        return try #require(context.makeImage())
    }

    private func blurredImage(_ image: CGImage) throws -> CGImage {
        let inputImage = CIImage(cgImage: image)
        let filter = try #require(CIFilter(name: "CIGaussianBlur"))
        filter.setValue(inputImage, forKey: kCIInputImageKey)
        filter.setValue(10, forKey: kCIInputRadiusKey)
        let outputImage = try #require(filter.outputImage)
            .cropped(to: inputImage.extent)
        return try #require(
            CIContext().createCGImage(
                outputImage,
                from: inputImage.extent,
            ),
        )
    }

    private func imageContext() throws -> CGContext {
        try #require(
            CGContext(
                data: nil,
                width: 640,
                height: 480,
                bitsPerComponent: 8,
                bytesPerRow: 640 * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
            ),
        )
    }
}
