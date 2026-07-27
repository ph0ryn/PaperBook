import CoreGraphics
@testable import PaperBookCamera
import Testing

struct CameraFrameSignalDetectorTests {
    @Test func `pure black frame has no image signal`() throws {
        let image = try #require(makeSolidImage(red: 0, green: 0, blue: 0))

        #expect(!CameraFrameSignalDetector.hasImageSignal(image))
    }

    @Test func `visible frame has an image signal`() throws {
        let image = try #require(
            makeSolidImage(red: 120, green: 80, blue: 40),
        )

        #expect(CameraFrameSignalDetector.hasImageSignal(image))
    }

    private func makeSolidImage(
        red: UInt8,
        green: UInt8,
        blue: UInt8,
    ) -> CGImage? {
        var pixel = [red, green, blue, UInt8.max]
        guard
            let context = CGContext(
                data: &pixel,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue,
            )
        else {
            return nil
        }

        return context.makeImage()
    }
}
