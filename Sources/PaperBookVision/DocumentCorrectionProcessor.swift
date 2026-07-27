import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import PaperBook
import UniformTypeIdentifiers
import Vision

public enum DocumentCorrectionError: Error, Equatable, Sendable {
    case invalidImageData
    case imageDecodeFailed
    case imageNormalizationFailed
    case documentNotDetected
    case detectionFailed(String)
    case perspectiveCorrectionFailed
    case jpegEncodingFailed
}

/// Detects a document on the full-resolution original and emits an immutable
/// JPEG candidate. It has no persistence or UI dependency; callers can hand the
/// returned bytes to `ArtifactStore` while the next page is being captured.
public actor DocumentCorrectionProcessor {
    private let parameters: DocumentCorrectionParameters
    private let imageContext: CIContext

    public init(
        parameters: DocumentCorrectionParameters? = nil,
        imageContext: CIContext = CIContext(),
    ) throws {
        self.parameters = try parameters ?? DocumentCorrectionParameters()
        self.imageContext = imageContext
    }

    public func process(
        originalData: Data,
    ) async throws -> CorrectedImageOutput {
        guard !originalData.isEmpty else {
            throw DocumentCorrectionError.invalidImageData
        }

        let source = CGImageSourceCreateWithData(
            originalData as CFData,
            nil,
        )
        guard let source else {
            throw DocumentCorrectionError.invalidImageData
        }
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw DocumentCorrectionError.imageDecodeFailed
        }

        let orientation = exifOrientation(from: source)
        let normalizedImage = try normalize(image, orientation: orientation)
        let observation = try await detect(on: normalizedImage)
        let corrected = try correct(
            normalizedImage,
            quadrilateral: observation.quadrilateral,
        )
        let encodedJPEG = try encodeJPEG(
            corrected,
            quality: parameters.jpegQuality,
        )
        let qualityState = observation.confidence >= parameters.minimumVisionConfidence
            ? ArtifactQualityState.accepted
            : ArtifactQualityState.needsReview

        return CorrectedImageOutput(
            encodedJPEG: encodedJPEG,
            quadrilateral: observation.quadrilateral,
            visionConfidence: observation.confidence,
            qualityState: qualityState,
        )
    }

    private func detect(on image: CGImage) async throws -> DetectionResult {
        let request = DetectDocumentSegmentationRequest(.revision1)
        let document: DetectedDocumentObservation?
        do {
            document = try await request.perform(on: image, orientation: .up)
        } catch {
            throw DocumentCorrectionError.detectionFailed(String(describing: error))
        }
        guard let document else {
            throw DocumentCorrectionError.documentNotDetected
        }

        do {
            return try DetectionResult(
                quadrilateral: NormalizedQuadrilateral(
                    topLeft: normalizedPoint(document.topLeft),
                    topRight: normalizedPoint(document.topRight),
                    bottomRight: normalizedPoint(document.bottomRight),
                    bottomLeft: normalizedPoint(document.bottomLeft),
                ),
                confidence: Double(document.confidence),
            )
        } catch {
            throw DocumentCorrectionError.detectionFailed(
                "Vision returned an invalid normalized quadrilateral: \(error)",
            )
        }
    }

    private func normalize(
        _ image: CGImage,
        orientation: CGImagePropertyOrientation,
    ) throws -> CGImage {
        guard orientation != .up else {
            return image
        }
        let input = CIImage(cgImage: image)
            .oriented(forExifOrientation: Int32(orientation.rawValue))
        guard
            input.extent.width >= 1,
            input.extent.height >= 1,
            let normalized = imageContext.createCGImage(input, from: input.extent)
        else {
            throw DocumentCorrectionError.imageNormalizationFailed
        }
        return normalized
    }

    private func correct(
        _ image: CGImage,
        quadrilateral: NormalizedQuadrilateral,
    ) throws -> CGImage {
        let input = CIImage(cgImage: image)
        guard let filter = CIFilter(name: "CIPerspectiveCorrection") else {
            throw DocumentCorrectionError.perspectiveCorrectionFailed
        }

        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(vector(for: quadrilateral.topLeft, in: input.extent), forKey: "inputTopLeft")
        filter.setValue(vector(for: quadrilateral.topRight, in: input.extent), forKey: "inputTopRight")
        filter.setValue(vector(for: quadrilateral.bottomRight, in: input.extent), forKey: "inputBottomRight")
        filter.setValue(vector(for: quadrilateral.bottomLeft, in: input.extent), forKey: "inputBottomLeft")

        guard
            let output = filter.outputImage,
            output.extent.width.isFinite,
            output.extent.height.isFinite,
            output.extent.width >= 1,
            output.extent.height >= 1,
            let corrected = imageContext.createCGImage(output, from: output.extent)
        else {
            throw DocumentCorrectionError.perspectiveCorrectionFailed
        }
        return corrected
    }

    private func encodeJPEG(_ image: CGImage, quality: Double) throws -> Data {
        let data = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                data,
                UTType.jpeg.identifier as CFString,
                1,
                nil,
            )
        else {
            throw DocumentCorrectionError.jpegEncodingFailed
        }

        CGImageDestinationAddImage(
            destination,
            image,
            [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary,
        )
        guard CGImageDestinationFinalize(destination) else {
            throw DocumentCorrectionError.jpegEncodingFailed
        }
        return data as Data
    }

    private func normalizedPoint(
        _ point: Vision.NormalizedPoint,
    ) throws -> PaperBook.NormalizedPoint {
        try PaperBook.NormalizedPoint(x: Double(point.x), y: Double(point.y))
    }

    private func vector(
        for point: PaperBook.NormalizedPoint,
        in extent: CGRect,
    ) -> CIVector {
        CIVector(
            x: extent.minX + CGFloat(point.x) * extent.width,
            y: extent.minY + CGFloat(point.y) * extent.height,
        )
    }

    private func exifOrientation(
        from source: CGImageSource,
    ) -> CGImagePropertyOrientation {
        guard
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
            as? [CFString: Any],
            let rawValue = properties[kCGImagePropertyOrientation] as? NSNumber,
            let orientation = CGImagePropertyOrientation(
                rawValue: rawValue.uint32Value,
            )
        else {
            return .up
        }
        return orientation
    }
}

private struct DetectionResult {
    let quadrilateral: NormalizedQuadrilateral
    let confidence: Double
}
