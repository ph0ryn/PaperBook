import CoreGraphics
import Foundation
import ImageIO
import PaperBook
@testable import PaperBookCamera
import Testing
import UniformTypeIdentifiers

struct CameraEncodedImageValidatorTests {
    @Test func `JPEG validation accepts matching encoded bytes`() throws {
        let data = try encodedImage(type: .jpeg)

        try CameraEncodedImageValidator.validate(
            data,
            expected: .jpeg,
        )
    }

    @Test func `HEIC validation accepts matching encoded bytes`() throws {
        let data = try encodedImage(type: .heic)

        try CameraEncodedImageValidator.validate(
            data,
            expected: .heic,
        )
    }

    @Test func `encoded type mismatch is rejected`() throws {
        let jpeg = try encodedImage(type: .jpeg)

        do {
            try CameraEncodedImageValidator.validate(
                jpeg,
                expected: .heic,
            )
            Issue.record("Expected HEIC validation to reject JPEG bytes.")
        } catch let error as CameraCaptureError {
            #expect(
                error == .encodedImageTypeMismatch(expected: .heic),
            )
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func `malformed image signature is rejected`() {
        let malformedJPEG = Data([
            0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0xFF, 0xD9,
        ])

        do {
            try CameraEncodedImageValidator.validate(
                malformedJPEG,
                expected: .jpeg,
            )
            Issue.record("Expected malformed JPEG bytes to fail.")
        } catch let error as CameraCaptureError {
            #expect(
                error == .encodedImageTypeMismatch(expected: .jpeg),
            )
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func `empty encoded image is rejected`() {
        do {
            try CameraEncodedImageValidator.validate(
                Data(),
                expected: .jpeg,
            )
            Issue.record("Expected empty image validation to fail.")
        } catch let error as CameraCaptureError {
            #expect(error == .emptyEncodedImage)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }
}

private func encodedImage(type: UTType) throws -> Data {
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
        throw EncodedImageFixtureError.couldNotCreateContext
    }

    context.setFillColor(red: 0.9, green: 0.9, blue: 0.85, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    guard let image = context.makeImage() else {
        throw EncodedImageFixtureError.couldNotCreateImage
    }

    let data = NSMutableData()
    guard
        let destination = CGImageDestinationCreateWithData(
            data,
            type.identifier as CFString,
            1,
            nil,
        )
    else {
        throw EncodedImageFixtureError.couldNotCreateDestination
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw EncodedImageFixtureError.couldNotFinalize
    }
    return data as Data
}

private enum EncodedImageFixtureError: Error {
    case couldNotCreateContext
    case couldNotCreateImage
    case couldNotCreateDestination
    case couldNotFinalize
}
