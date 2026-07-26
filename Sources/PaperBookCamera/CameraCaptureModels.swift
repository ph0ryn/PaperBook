import CoreGraphics
import Foundation
import PaperBook

public struct CameraAnalysisFrame: Sendable {
    public let sequence: UInt64
    public let timestampMilliseconds: Int64
    public let image: CGImage

    public init(
        sequence: UInt64,
        timestampMilliseconds: Int64,
        image: CGImage,
    ) {
        self.sequence = sequence
        self.timestampMilliseconds = timestampMilliseconds
        self.image = image
    }
}

public struct CameraCapturedPhoto: Sendable {
    public let encodedImage: Data
    public let fileType: OriginalImageFileType
    public let capturedAt: Date

    public init(
        encodedImage: Data,
        fileType: OriginalImageFileType,
        capturedAt: Date,
    ) {
        self.encodedImage = encodedImage
        self.fileType = fileType
        self.capturedAt = capturedAt
    }
}

public enum CameraAnalysisConfigurationError: Error, Equatable, Sendable {
    case intervalMustBePositive
    case cameraMustBeStopped
}

public enum CameraCaptureError: Error, Equatable, Sendable {
    case sessionNotRunning
    case photoOutputNotReady
    case captureAlreadyInFlight
    case captureFailed(detail: String)
    case emptyEncodedImage
    case encodedImageTypeMismatch(expected: OriginalImageFileType)
}
