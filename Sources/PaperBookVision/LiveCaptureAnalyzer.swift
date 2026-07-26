import CoreGraphics
import ImageIO
import PaperBook
import Vision

public actor LiveCaptureAnalyzer {
    private let parameters: LiveCaptureProcessingParameters
    private var previousQuadrilateral: NormalizedQuadrilateral?

    public init(parameters: LiveCaptureProcessingParameters) {
        self.parameters = parameters
    }

    public func reset() {
        previousQuadrilateral = nil
    }

    public func analyze(
        _ image: CGImage,
    ) async throws -> LiveCaptureAnalysisResult {
        let request = DetectDocumentSegmentationRequest(.revision1)
        guard
            let detectedDocument = try await request.perform(
                on: image,
                orientation: .up,
            )
        else {
            previousQuadrilateral = nil
            return .noDocument
        }

        let quadrilateral = try NormalizedQuadrilateral(
            topLeft: normalizedPoint(detectedDocument.topLeft),
            topRight: normalizedPoint(detectedDocument.topRight),
            bottomRight: normalizedPoint(detectedDocument.bottomRight),
            bottomLeft: normalizedPoint(detectedDocument.bottomLeft),
        )
        let temporalMetrics = QuadrilateralMetrics.compare(
            previous: previousQuadrilateral,
            current: quadrilateral,
        )
        let imageMetrics = try ImageQualityMetrics.measure(
            image,
            region: quadrilateral,
        )
        let metrics = try LiveCaptureMetrics(
            documentAreaRatio: QuadrilateralMetrics.area(of: quadrilateral),
            sharpness: imageMetrics.sharpness,
            meanLuminance: imageMetrics.meanLuminance,
            clippedHighlightRatio: imageMetrics.clippedHighlightRatio,
            crushedShadowRatio: imageMetrics.crushedShadowRatio,
            cornerMotion: temporalMetrics?.cornerMotion,
            areaChangeRatio: temporalMetrics?.areaChangeRatio,
            intersectionOverUnion: temporalMetrics?.intersectionOverUnion,
        )
        let observation = try LiveCaptureObservation(
            quadrilateral: quadrilateral,
            visionConfidence: Double(detectedDocument.confidence),
            metrics: metrics,
        )

        previousQuadrilateral = quadrilateral
        return LiveCaptureAnalysisResult.classify(
            observation: observation,
            using: parameters,
        )
    }

    private func normalizedPoint(
        _ point: Vision.NormalizedPoint,
    ) throws -> PaperBook.NormalizedPoint {
        try PaperBook.NormalizedPoint(
            x: Double(point.x),
            y: Double(point.y),
        )
    }
}
