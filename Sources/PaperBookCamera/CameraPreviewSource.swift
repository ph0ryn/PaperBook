@preconcurrency import AVFoundation

public protocol CameraPreviewSource: Sendable {
    func connect(to target: any CameraPreviewTarget)
}

public protocol CameraPreviewTarget: AnyObject {
    func setSession(_ session: AVCaptureSession)
}

struct DefaultCameraPreviewSource: CameraPreviewSource {
    private let session: AVCaptureSession

    init(session: AVCaptureSession) {
        self.session = session
    }

    func connect(to target: any CameraPreviewTarget) {
        target.setSession(session)
    }
}
