import CoreGraphics
import Foundation
import PaperBook

public struct CameraAnalysisFrame: Sendable {
    public let deviceID: String
    public let sequence: UInt64
    public let timestampMilliseconds: Int64
    public let image: CGImage
    public let hasImageSignal: Bool

    public init(
        deviceID: String,
        sequence: UInt64,
        timestampMilliseconds: Int64,
        image: CGImage,
        hasImageSignal: Bool,
    ) {
        self.deviceID = deviceID
        self.sequence = sequence
        self.timestampMilliseconds = timestampMilliseconds
        self.image = image
        self.hasImageSignal = hasImageSignal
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

public enum CameraDeviceSelectionError: Error, Equatable, Sendable {
    case cameraStateDoesNotAllowSelection
    case deviceUnavailable(id: String)
    case deviceSuspended(deviceName: String)
    case inputCreationFailed(deviceName: String)
    case inputReplacementFailed(deviceName: String)
    case inputRollbackFailed(
        previousDeviceName: String,
        requestedDeviceName: String,
    )
}

public enum CameraCaptureError: Error, Equatable, Sendable {
    case sessionNotRunning
    case photoOutputNotReady
    case captureAlreadyInFlight
    case captureFailed(detail: String)
    case emptyEncodedImage
    case encodedImageTypeMismatch(expected: OriginalImageFileType)
}
