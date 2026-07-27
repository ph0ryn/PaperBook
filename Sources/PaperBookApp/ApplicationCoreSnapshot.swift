import PaperBook

struct ApplicationCoreSnapshot: Equatable {
    let cameraState: CameraPreviewState
    let captureState: LiveCaptureWorkflowState
    let latestAnalysisResult: LiveCaptureAnalysisResult?
    let qualifyingSampleCount: Int
    let storageFailureDetail: String?
    let recognitionIssueDetail: String?
    let completedCaptureCount: Int

    var locksCameraControls: Bool {
        switch captureState {
        case .captureRequested, .savingOriginal:
            true
        case .searching, .adjusting, .stabilizing, .captureFailed,
             .waitingForChange, .storagePaused, .paused, .stopped:
            false
        }
    }
}
