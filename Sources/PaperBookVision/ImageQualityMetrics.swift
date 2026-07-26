import Accelerate
import CoreGraphics
import PaperBook

struct ImageQualityMetrics: Equatable {
    let sharpness: Double
    let meanLuminance: Double
    let clippedHighlightRatio: Double
    let crushedShadowRatio: Double

    static func measure(
        _ image: CGImage,
        region: NormalizedQuadrilateral,
    ) throws -> ImageQualityMetrics {
        let luminancePlane = try LuminancePlane(image: image)
        let bounds = PixelBounds(
            quadrilateral: region,
            width: luminancePlane.width,
            height: luminancePlane.height,
        )
        let pixels = luminancePlane.pixels(in: bounds)

        guard !pixels.isEmpty else {
            throw LiveCaptureAnalyzerError.emptyDocumentRegion
        }

        var normalizedPixels = [Float](repeating: 0, count: pixels.count)
        vDSP.convertElements(of: pixels, to: &normalizedPixels)
        vDSP.divide(normalizedPixels, 255, result: &normalizedPixels)

        let meanLuminance = Double(vDSP.mean(normalizedPixels))
        let clippedHighlightRatio = Double(
            pixels.lazy.count(where: { $0 >= 250 }),
        ) / Double(pixels.count)
        let crushedShadowRatio = Double(
            pixels.lazy.count(where: { $0 <= 5 }),
        ) / Double(pixels.count)
        let sharpness = normalizedLaplacianVariance(
            plane: luminancePlane,
            bounds: bounds,
        )

        return ImageQualityMetrics(
            sharpness: sharpness,
            meanLuminance: meanLuminance,
            clippedHighlightRatio: clippedHighlightRatio,
            crushedShadowRatio: crushedShadowRatio,
        )
    }

    private static func normalizedLaplacianVariance(
        plane: LuminancePlane,
        bounds: PixelBounds,
    ) -> Double {
        guard bounds.width >= 3, bounds.height >= 3 else {
            return 0
        }

        var laplacian: [Float] = []
        laplacian.reserveCapacity((bounds.width - 2) * (bounds.height - 2))

        for row in (bounds.minimumY + 1) ..< (bounds.maximumY - 1) {
            for column in (bounds.minimumX + 1) ..< (bounds.maximumX - 1) {
                let center = Float(plane[column, row]) * 4
                let neighbors =
                    Float(plane[column - 1, row])
                        + Float(plane[column + 1, row])
                        + Float(plane[column, row - 1])
                        + Float(plane[column, row + 1])
                laplacian.append((center - neighbors) / 1020)
            }
        }

        guard !laplacian.isEmpty else {
            return 0
        }

        let mean = vDSP.mean(laplacian)
        let variance = max(0, vDSP.meanSquare(laplacian) - (mean * mean))

        // The scale only normalizes the provisional metric into 0...1. The
        // acceptance threshold remains injectable and versioned in the domain.
        return min(1, Double(variance) * 100)
    }
}

enum LiveCaptureAnalyzerError: Error, Equatable {
    case grayscaleRenderingFailed
    case emptyDocumentRegion
}

private struct LuminancePlane {
    let width: Int
    let height: Int
    private let storage: [UInt8]

    init(image: CGImage) throws {
        let imageWidth = image.width
        let imageHeight = image.height
        var storage = [UInt8](
            repeating: 0,
            count: imageWidth * imageHeight,
        )

        let rendered = storage.withUnsafeMutableBytes { bytes in
            guard
                let context = CGContext(
                    data: bytes.baseAddress,
                    width: imageWidth,
                    height: imageHeight,
                    bitsPerComponent: 8,
                    bytesPerRow: imageWidth,
                    space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue,
                )
            else {
                return false
            }

            context.draw(
                image,
                in: CGRect(
                    x: 0,
                    y: 0,
                    width: imageWidth,
                    height: imageHeight,
                ),
            )
            return true
        }

        guard rendered else {
            throw LiveCaptureAnalyzerError.grayscaleRenderingFailed
        }
        width = imageWidth
        height = imageHeight
        self.storage = storage
    }

    subscript(column: Int, row: Int) -> UInt8 {
        storage[(row * width) + column]
    }

    func pixels(in bounds: PixelBounds) -> [UInt8] {
        var pixels: [UInt8] = []
        pixels.reserveCapacity(bounds.width * bounds.height)

        for row in bounds.minimumY ..< bounds.maximumY {
            let rowStart = (row * width) + bounds.minimumX
            let rowEnd = rowStart + bounds.width
            pixels.append(contentsOf: storage[rowStart ..< rowEnd])
        }

        return pixels
    }
}

private struct PixelBounds {
    let minimumX: Int
    let maximumX: Int
    let minimumY: Int
    let maximumY: Int

    var width: Int {
        maximumX - minimumX
    }

    var height: Int {
        maximumY - minimumY
    }

    init(
        quadrilateral: NormalizedQuadrilateral,
        width: Int,
        height: Int,
    ) {
        let points = [
            quadrilateral.topLeft,
            quadrilateral.topRight,
            quadrilateral.bottomRight,
            quadrilateral.bottomLeft,
        ]
        let minimumNormalizedX = points.map(\.x).min() ?? 0
        let maximumNormalizedX = points.map(\.x).max() ?? 1
        let minimumNormalizedY = points.map(\.y).min() ?? 0
        let maximumNormalizedY = points.map(\.y).max() ?? 1

        minimumX = max(0, min(width - 1, Int(floor(minimumNormalizedX * Double(width)))))
        maximumX = max(
            minimumX + 1,
            min(width, Int(ceil(maximumNormalizedX * Double(width)))),
        )
        minimumY = max(0, min(height - 1, Int(floor(minimumNormalizedY * Double(height)))))
        maximumY = max(
            minimumY + 1,
            min(height, Int(ceil(maximumNormalizedY * Double(height)))),
        )
    }
}
