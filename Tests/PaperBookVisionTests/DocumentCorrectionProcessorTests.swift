import CoreGraphics
import Foundation
import ImageIO
import PaperBook
import PaperBookVision
import Testing
import UniformTypeIdentifiers

@Test func `document correction emits jpeg from full resolution original`() async throws {
    let processor = try DocumentCorrectionProcessor(
        parameters: DocumentCorrectionParameters(
            jpegQuality: 0.9,
            minimumVisionConfidence: 0,
        ),
    )
    let original = try syntheticJPEG()

    let output = try await processor.process(originalData: original)
    #expect(!output.encodedJPEG.isEmpty)
    #expect(output.encodedJPEG[output.encodedJPEG.startIndex] == 0xFF)
    #expect(output.encodedJPEG[output.encodedJPEG.index(after: output.encodedJPEG.startIndex)] == 0xD8)
    #expect(output.visionConfidence >= 0)
    #expect(output.qualityState == .accepted)

    let source = try #require(
        CGImageSourceCreateWithData(output.encodedJPEG as CFData, nil),
    )
    let corrected = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    #expect(corrected.width > 0)
    #expect(corrected.height > 0)
}

@Test func `document correction returns a typed error for missing document`() async throws {
    let processor = try DocumentCorrectionProcessor()
    let original = try uniformJPEG()

    do {
        _ = try await processor.process(originalData: original)
        Issue.record("Uniform input unexpectedly produced a corrected image.")
    } catch let error as DocumentCorrectionError {
        #expect(error == .documentNotDetected)
    }
}

private func syntheticJPEG() throws -> Data {
    let context = try #require(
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
    context.setFillColor(CGColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 640, height: 480))
    context.setFillColor(CGColor(red: 0.8, green: 0.8, blue: 0.78, alpha: 1))
    context.fill(CGRect(x: 100, y: 60, width: 440, height: 360))
    context.setStrokeColor(CGColor(red: 0.05, green: 0.05, blue: 0.05, alpha: 1))
    context.setLineWidth(6)
    context.stroke(CGRect(x: 100, y: 60, width: 440, height: 360))
    return try encodeJPEG(image: #require(context.makeImage()))
}

private func uniformJPEG() throws -> Data {
    let context = try #require(
        CGContext(
            data: nil,
            width: 320,
            height: 240,
            bitsPerComponent: 8,
            bytesPerRow: 320 * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
        ),
    )
    context.setFillColor(CGColor(red: 0.45, green: 0.45, blue: 0.45, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 320, height: 240))
    return try encodeJPEG(image: #require(context.makeImage()))
}

private func encodeJPEG(image: CGImage) throws -> Data {
    let data = NSMutableData()
    let destination = try #require(
        CGImageDestinationCreateWithData(
            data,
            UTType.jpeg.identifier as CFString,
            1,
            nil,
        ),
    )
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
}
