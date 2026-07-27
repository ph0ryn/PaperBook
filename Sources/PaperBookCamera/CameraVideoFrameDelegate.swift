@preconcurrency import AVFoundation
import CoreImage
import Dispatch
import Foundation

final class CameraVideoFrameDelegate: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    /// This transport size bounds analysis cost; it is not a product quality threshold.
    private static let maximumImageDimension: CGFloat = 640

    private let deviceID: String
    private let continuation: AsyncStream<CameraAnalysisFrame>.Continuation
    private let imageContext = CIContext()
    private let lock = NSLock()

    private var gate: CameraFrameIntervalGate
    private var isActive = true

    init(
        deviceID: String,
        intervalMilliseconds: Int64,
        continuation: AsyncStream<CameraAnalysisFrame>.Continuation,
    ) {
        self.deviceID = deviceID
        gate = CameraFrameIntervalGate(
            intervalMilliseconds: intervalMilliseconds,
        )
        self.continuation = continuation
    }

    func invalidate() {
        lock.withLock {
            isActive = false
        }
    }

    func captureOutput(
        _: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from _: AVCaptureConnection,
    ) {
        let timestampMilliseconds = Int64(
            clamping: DispatchTime.now().uptimeNanoseconds / 1_000_000,
        )
        let sequence: UInt64? = lock.withLock {
            guard isActive else {
                return nil
            }
            return gate.takeSequence(at: timestampMilliseconds)
        }
        guard
            let sequence,
            let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer)
        else {
            return
        }

        let image = CIImage(cvPixelBuffer: pixelBuffer)
        let maximumDimension = max(image.extent.width, image.extent.height)
        let scale = min(1, Self.maximumImageDimension / maximumDimension)
        let analysisImage = image.transformed(
            by: CGAffineTransform(scaleX: scale, y: scale),
        )
        guard
            let cgImage = imageContext.createCGImage(
                analysisImage,
                from: analysisImage.extent,
            )
        else {
            return
        }

        lock.withLock {
            guard isActive else {
                return
            }
            continuation.yield(
                CameraAnalysisFrame(
                    deviceID: deviceID,
                    sequence: sequence,
                    timestampMilliseconds: timestampMilliseconds,
                    image: cgImage,
                    hasImageSignal:
                    CameraFrameSignalDetector.hasImageSignal(cgImage),
                ),
            )
        }
    }
}
