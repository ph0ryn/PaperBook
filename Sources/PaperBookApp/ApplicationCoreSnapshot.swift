import PaperBook

struct ApplicationCoreSnapshot: Equatable {
    let cameraState: CameraPreviewState
    let cameraVideoSignalState: CameraVideoSignalState
    let captureState: LiveCaptureWorkflowState
    let latestAnalysisResult: LiveCaptureAnalysisResult?
    let qualifyingSampleCount: Int
    let storageFailureDetail: String?
    let recognitionIssueDetail: String?
    let cameraSelectionIssueDetail: String?
    let pageChangeEvaluationState: PageChangeEvaluationState?
    let isPostCaptureDelayActive: Bool
    let isCorrectionInProgress: Bool
    let correctionIssueDetail: String?
    let completedCaptureCount: Int
    let completedCorrectionCount: Int
    let automaticCaptureEnabled: Bool
    let cameraDevices: [CameraDeviceDescriptor]
    let selectedCameraDeviceID: String?

    var locksCameraControls: Bool {
        switch captureState {
        case .captureRequested, .savingOriginal:
            true
        case .searching, .adjusting, .stabilizing, .captureFailed,
             .waitingForChange, .storagePaused, .paused, .stopped:
            false
        }
    }

    var locksCameraSelection: Bool {
        locksCameraControls || captureState == .waitingForChange
    }
}
