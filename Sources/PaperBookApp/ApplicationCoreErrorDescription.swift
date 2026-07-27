import Foundation
import PaperBookCamera

enum ApplicationCoreErrorDescription {
    static func describe(_ error: any Error) -> String {
        if
            let localizedError = error as? LocalizedError,
            let description = localizedError.errorDescription
        {
            return description
        }
        return String(describing: error)
    }

    static func cameraCapture(_ error: any Error) -> String {
        guard let cameraError = error as? CameraCaptureError else {
            return describe(error)
        }

        switch cameraError {
        case .sessionNotRunning:
            return "The camera session stopped before the photo was captured."
        case .photoOutputNotReady:
            return "The camera was not ready to capture a photo."
        case .captureAlreadyInFlight:
            return "A photo capture was already in progress."
        case let .captureFailed(detail):
            return detail
        case .emptyEncodedImage:
            return "The camera returned an empty encoded photo."
        case let .encodedImageTypeMismatch(expected):
            return "The encoded photo did not match the expected "
                + "\(expected.fileExtension.uppercased()) format."
        }
    }

    static func cameraSelection(_ error: any Error) -> String {
        guard let selectionError = error as? CameraDeviceSelectionError else {
            return describe(error)
        }

        switch selectionError {
        case .cameraStateDoesNotAllowSelection:
            return "Wait for the current camera operation to finish before switching cameras."
        case let .deviceUnavailable(id):
            return "The selected camera is no longer available (\(id))."
        case let .deviceSuspended(deviceName):
            return "\(deviceName) is connected but currently unavailable. "
                + "Unlock or wake the camera device, then try again."
        case let .inputCreationFailed(deviceName):
            return "PaperBook could not open \(deviceName)."
        case let .inputReplacementFailed(deviceName):
            return "PaperBook could not switch to \(deviceName)."
        case let .inputRollbackFailed(previousDeviceName, requestedDeviceName):
            return "PaperBook could not switch from \(previousDeviceName) to "
                + "\(requestedDeviceName), and the previous camera could not "
                + "be restored. Retry the camera."
        }
    }
}
