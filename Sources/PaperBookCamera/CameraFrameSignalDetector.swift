import CoreGraphics

enum CameraFrameSignalDetector {
    static func hasImageSignal(_ image: CGImage) -> Bool {
        var pixel = [UInt8](repeating: 0, count: 4)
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
            return true
        }

        context.interpolationQuality = .low
        context.draw(
            image,
            in: CGRect(x: 0, y: 0, width: 1, height: 1),
        )
        return pixel[0] != 0 || pixel[1] != 0 || pixel[2] != 0
    }
}
