import CoreGraphics
import CoreImage
import PaperBook

// The detector keeps its image-normalization pipeline beside its comparison logic.
// swiftlint:disable file_length
public enum PageChangeDetectorError: Error, Equatable, Sendable {
    case imageNormalizationFailed
}

public actor PageChangeDetector {
    private let parameters: PageChangeDetectionParameters
    private let imageContext = CIContext()

    private var referenceSignature: PageAppearanceSignature?
    private var previousCandidateSignature: PageAppearanceSignature?
    private var confirmationTracker: PageChangeConfirmationTracker

    public init(
        parameters: PageChangeDetectionParameters = .provisional(),
    ) {
        self.parameters = parameters
        confirmationTracker = PageChangeConfirmationTracker(
            parameters: parameters,
        )
    }

    public func setReference(
        _ image: CGImage,
        quadrilateral: NormalizedQuadrilateral,
    ) throws {
        referenceSignature = try makeSignature(
            for: image,
            quadrilateral: quadrilateral,
        )
        resetTracking()
    }

    public func clearReference() {
        referenceSignature = nil
        resetTracking()
    }

    public func resetChangeTracking() {
        resetTracking()
    }

    // swiftlint:disable:next function_body_length
    public func evaluate(
        _ image: CGImage,
        quadrilateral: NormalizedQuadrilateral,
        observedAtMilliseconds: UInt64,
    ) throws -> PageChangeEvaluation {
        guard let referenceSignature else {
            return PageChangeEvaluation(
                state: .indeterminate(.referenceNotSet),
            )
        }

        let signature = try makeSignature(
            for: image,
            quadrilateral: quadrilateral,
        )

        let referenceLuminanceDifference = Self.luminanceDifference(
            referenceSignature,
            signature,
        )
        let referencePerceptualHashDistance = Self.perceptualHashDistance(
            referenceSignature,
            signature,
        )
        let differsInLuminance =
            referenceLuminanceDifference
                >= parameters.minimumReferenceLuminanceDifference
        let differsInPerceptualHash =
            referencePerceptualHashDistance
                >= parameters.minimumReferencePerceptualHashDistance

        guard differsInLuminance || differsInPerceptualHash else {
            resetTracking()
            return try evaluation(
                state: .samePage,
                referenceLuminanceDifference:
                referenceLuminanceDifference,
                referencePerceptualHashDistance:
                referencePerceptualHashDistance,
            )
        }
        guard differsInLuminance, differsInPerceptualHash else {
            resetTracking()
            return try evaluation(
                state: .indeterminate(.conflictingEvidence),
                referenceLuminanceDifference:
                referenceLuminanceDifference,
                referencePerceptualHashDistance:
                referencePerceptualHashDistance,
            )
        }

        guard let previousCandidateSignature else {
            previousCandidateSignature = signature
            confirmationTracker.reset()
            return try evaluation(
                state: .changeCandidate(
                    consecutiveSampleCount: 0,
                    changedDurationMilliseconds: 0,
                ),
                referenceLuminanceDifference:
                referenceLuminanceDifference,
                referencePerceptualHashDistance:
                referencePerceptualHashDistance,
            )
        }

        let candidateLuminanceDifference = Self.luminanceDifference(
            previousCandidateSignature,
            signature,
        )
        let candidatePerceptualHashDistance = Self.perceptualHashDistance(
            previousCandidateSignature,
            signature,
        )
        guard
            candidateLuminanceDifference
            <= parameters.maximumCandidateLuminanceDifference,
            candidatePerceptualHashDistance
            <= parameters.maximumCandidatePerceptualHashDistance
        else {
            resetTracking()
            return try evaluation(
                state: .indeterminate(.candidateUnstable),
                referenceLuminanceDifference:
                referenceLuminanceDifference,
                referencePerceptualHashDistance:
                referencePerceptualHashDistance,
                candidateLuminanceDifference:
                candidateLuminanceDifference,
                candidatePerceptualHashDistance:
                candidatePerceptualHashDistance,
            )
        }

        self.previousCandidateSignature = signature
        let state = confirmationTracker.recordChanged(
            at: observedAtMilliseconds,
        )
        if case .indeterminate = state {
            resetTracking()
        }
        return try evaluation(
            state: state,
            referenceLuminanceDifference:
            referenceLuminanceDifference,
            referencePerceptualHashDistance:
            referencePerceptualHashDistance,
            candidateLuminanceDifference:
            candidateLuminanceDifference,
            candidatePerceptualHashDistance:
            candidatePerceptualHashDistance,
        )
    }
}

private extension PageChangeDetector {
    func makeSignature(
        for image: CGImage,
        quadrilateral: NormalizedQuadrilateral,
    ) throws -> PageAppearanceSignature {
        let correctedImage = try perspectiveCorrectedImage(
            image,
            quadrilateral: quadrilateral,
        )
        let pixels = try normalizedCentralLuminance(correctedImage)
        return PageAppearanceSignature(
            normalizedLuminance: pixels,
            perceptualHash: Self.perceptualHash(
                pixels,
                dimension: parameters.normalizedImageDimension,
            ),
        )
    }

    func perspectiveCorrectedImage(
        _ image: CGImage,
        quadrilateral: NormalizedQuadrilateral,
    ) throws -> CGImage {
        let inputImage = CIImage(cgImage: image)
        guard let filter = CIFilter(name: "CIPerspectiveCorrection") else {
            throw PageChangeDetectorError.imageNormalizationFailed
        }

        filter.setValue(inputImage, forKey: kCIInputImageKey)
        filter.setValue(
            vector(
                for: quadrilateral.topLeft,
                in: inputImage.extent,
            ),
            forKey: "inputTopLeft",
        )
        filter.setValue(
            vector(
                for: quadrilateral.topRight,
                in: inputImage.extent,
            ),
            forKey: "inputTopRight",
        )
        filter.setValue(
            vector(
                for: quadrilateral.bottomRight,
                in: inputImage.extent,
            ),
            forKey: "inputBottomRight",
        )
        filter.setValue(
            vector(
                for: quadrilateral.bottomLeft,
                in: inputImage.extent,
            ),
            forKey: "inputBottomLeft",
        )

        guard
            let outputImage = filter.outputImage,
            outputImage.extent.width.isFinite,
            outputImage.extent.height.isFinite,
            outputImage.extent.width >= 1,
            outputImage.extent.height >= 1,
            let correctedImage = imageContext.createCGImage(
                outputImage,
                from: outputImage.extent,
            )
        else {
            throw PageChangeDetectorError.imageNormalizationFailed
        }
        return correctedImage
    }

    func normalizedCentralLuminance(
        _ image: CGImage,
    ) throws -> [Double] {
        let insetRatio = parameters.centralRegionInsetRatio
        let insetX = Int(
            floor(Double(image.width) * insetRatio),
        )
        let insetY = Int(
            floor(Double(image.height) * insetRatio),
        )
        let cropRectangle = CGRect(
            x: insetX,
            y: insetY,
            width: image.width - (insetX * 2),
            height: image.height - (insetY * 2),
        )
        guard
            cropRectangle.width >= 1,
            cropRectangle.height >= 1,
            let centralImage = image.cropping(to: cropRectangle)
        else {
            throw PageChangeDetectorError.imageNormalizationFailed
        }

        let dimension = parameters.normalizedImageDimension
        var pixels = [UInt8](
            repeating: 0,
            count: dimension * dimension,
        )
        guard
            let context = CGContext(
                data: &pixels,
                width: dimension,
                height: dimension,
                bitsPerComponent: 8,
                bytesPerRow: dimension,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue,
            )
        else {
            throw PageChangeDetectorError.imageNormalizationFailed
        }

        context.interpolationQuality = .high
        context.draw(
            centralImage,
            in: CGRect(
                x: 0,
                y: 0,
                width: dimension,
                height: dimension,
            ),
        )
        return Self.normalizeIllumination(pixels)
    }

    func vector(
        for point: NormalizedPoint,
        in extent: CGRect,
    ) -> CIVector {
        CIVector(
            x: extent.minX + (CGFloat(point.x) * extent.width),
            y: extent.minY + (CGFloat(point.y) * extent.height),
        )
    }

    func evaluation(
        state: PageChangeEvaluationState,
        referenceLuminanceDifference: Double,
        referencePerceptualHashDistance: Double,
        candidateLuminanceDifference: Double? = nil,
        candidatePerceptualHashDistance: Double? = nil,
    ) throws -> PageChangeEvaluation {
        try PageChangeEvaluation(
            state: state,
            metrics: PageChangeMetrics(
                referenceLuminanceDifference:
                referenceLuminanceDifference,
                referencePerceptualHashDistance:
                referencePerceptualHashDistance,
                candidateLuminanceDifference:
                candidateLuminanceDifference,
                candidatePerceptualHashDistance:
                candidatePerceptualHashDistance,
            ),
        )
    }

    func resetTracking() {
        previousCandidateSignature = nil
        confirmationTracker.reset()
    }

    nonisolated static func normalizeIllumination(
        _ pixels: [UInt8],
    ) -> [Double] {
        guard !pixels.isEmpty else {
            return []
        }

        let values = pixels.map { Double($0) / 255 }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.reduce(0) {
            let difference = $1 - mean
            return $0 + (difference * difference)
        } / Double(values.count)
        let standardDeviation = max(sqrt(variance), 0.05)

        return values.map { value in
            let standardized = (value - mean) / standardDeviation
            return min(max((standardized + 3) / 6, 0), 1)
        }
    }

    nonisolated static func luminanceDifference(
        _ lhs: PageAppearanceSignature,
        _ rhs: PageAppearanceSignature,
    ) -> Double {
        guard
            lhs.normalizedLuminance.count
            == rhs.normalizedLuminance.count,
            !lhs.normalizedLuminance.isEmpty
        else {
            return 1
        }

        let totalDifference = zip(
            lhs.normalizedLuminance,
            rhs.normalizedLuminance,
        ).reduce(0) {
            $0 + abs($1.0 - $1.1)
        }
        return min(
            max(
                totalDifference
                    / Double(lhs.normalizedLuminance.count),
                0,
            ),
            1,
        )
    }

    nonisolated static func perceptualHashDistance(
        _ lhs: PageAppearanceSignature,
        _ rhs: PageAppearanceSignature,
    ) -> Double {
        Double(
            (lhs.perceptualHash ^ rhs.perceptualHash)
                .nonzeroBitCount,
        ) / 64
    }

    nonisolated static func perceptualHash(
        _ pixels: [Double],
        dimension: Int,
    ) -> UInt64 {
        guard
            dimension >= 9,
            pixels.count == dimension * dimension
        else {
            return 0
        }

        var hash: UInt64 = 0
        var bitIndex = 0
        for row in 0 ..< 8 {
            let sourceY = Int(
                (Double(row) * Double(dimension - 1) / 7).rounded(),
            )
            for column in 0 ..< 8 {
                let sourceX = Int(
                    (Double(column) * Double(dimension - 1) / 8)
                        .rounded(),
                )
                let nextSourceX = Int(
                    (Double(column + 1) * Double(dimension - 1) / 8)
                        .rounded(),
                )
                let left = pixels[(sourceY * dimension) + sourceX]
                let right = pixels[(sourceY * dimension) + nextSourceX]
                if left > right {
                    hash |= UInt64(1) << UInt64(bitIndex)
                }
                bitIndex += 1
            }
        }
        return hash
    }
}

private struct PageAppearanceSignature {
    let normalizedLuminance: [Double]
    let perceptualHash: UInt64
}
