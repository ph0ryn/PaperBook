import SwiftUI

struct PaperBookWorkspaceView: View {
    @ObservedObject var cameraViewModel: CameraViewModel
    @ObservedObject var libraryViewModel: LibraryViewModel

    var body: some View {
        HStack(spacing: 0) {
            cameraContent

            Divider()

            LibrarySidebar(
                viewModel: libraryViewModel,
                retry: retryLibrary,
            )
            .frame(width: 310)
        }
        .frame(minWidth: 860, minHeight: 560)
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: cameraViewModel.completedCaptureCount) {
            previousCount, currentCount in
            guard currentCount > previousCount else {
                return
            }
            Task {
                await libraryViewModel.refreshSummary()
            }
        }
        .onChange(of: cameraViewModel.completedCorrectionCount) {
            previousCount, currentCount in
            guard currentCount > previousCount else {
                return
            }
            Task {
                await libraryViewModel.refreshSummary()
            }
        }
    }

    private var cameraContent: some View {
        ZStack {
            Color.black

            CameraPreviewView(source: cameraViewModel.previewSource)

            if
                cameraStatus.isLive,
                cameraViewModel.captureState == .waitingForChange
            {
                CaptureCompletionOverlay(
                    pageNumber: cameraViewModel.completedCaptureCount,
                    pageChangeState:
                    cameraViewModel.pageChangeEvaluationState,
                    minimumChangedSampleCount:
                    cameraViewModel.minimumConsecutiveChangedSamples,
                    isPostCaptureDelayActive:
                    cameraViewModel.isPostCaptureDelayActive,
                    isCorrectionInProgress:
                    cameraViewModel.isCorrectionInProgress,
                    correctionIssueDetail:
                    cameraViewModel.correctionIssueDetail,
                    hasCorrectedImage:
                    cameraViewModel.completedCorrectionCount
                        >= cameraViewModel.completedCaptureCount,
                )
                .padding(24)
            }

            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 12) {
                        CameraStatusBadge(status: cameraStatus)

                        if cameraViewModel.automaticCaptureEnabled {
                            LiveCaptureStatusBadge(status: liveCaptureStatus)
                        } else {
                            AutomaticCaptureUnavailableBadge(
                                detail: automaticCaptureUnavailableDetail,
                            )
                        }

                        if let correctionIssueDetail =
                            cameraViewModel.correctionIssueDetail
                        {
                            CorrectionFailureBadge(
                                detail: correctionIssueDetail,
                            )
                        }
                    }

                    Spacer()

                    CameraDevicePicker(
                        devices: cameraViewModel.cameraDevices,
                        selectedDeviceID:
                        cameraViewModel.selectedCameraDeviceID,
                        selectionIssueDetail:
                        cameraViewModel.cameraSelectionIssueDetail,
                        isDisabled:
                        cameraViewModel.locksCameraSelection
                            || !cameraViewModel.state.canSelectDevice,
                        select: cameraViewModel.selectCameraDevice,
                    )
                }

                Spacer()

                if !cameraStatus.isLive {
                    CameraStatusMessage(status: cameraStatus)
                        .padding(.bottom, 28)
                }

                CameraControls(
                    cameraState: cameraViewModel.state,
                    actionsLocked:
                    cameraViewModel.locksCameraControls,
                    start: cameraViewModel.start,
                    pause: cameraViewModel.pause,
                    resume: cameraViewModel.resume,
                    stop: cameraViewModel.stop,
                    retry: cameraViewModel.retry,
                )
            }
            .padding(24)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Camera preview and automatic capture")
    }

    private var cameraStatus: CameraStatusDescriptor {
        CameraStatusDescriptor(
            cameraState: cameraViewModel.state,
            videoSignalState: cameraViewModel.videoSignalState,
        )
    }

    private var automaticCaptureUnavailableDetail: String {
        switch libraryViewModel.state {
        case .idle, .loading:
            "Waiting for the local library. Camera preview remains available."
        case .ready:
            "Preparing automatic recognition and capture."
        case .recoveryRequired:
            "The local library needs recovery. Camera preview remains available."
        case .failed:
            "The local library could not be opened. Camera preview remains available."
        }
    }

    private var liveCaptureStatus: LiveCaptureStatusDescriptor {
        LiveCaptureStatusDescriptor(
            captureState: cameraViewModel.captureState,
            analysisResult: cameraViewModel.latestAnalysisResult,
            qualifyingSampleCount: cameraViewModel.qualifyingSampleCount,
            minimumQualifyingSampleCount:
            cameraViewModel.minimumConsecutiveQualifyingSamples,
            recognitionIssueDetail: cameraViewModel.recognitionIssueDetail,
            storageFailureDetail: cameraViewModel.storageFailureDetail,
        )
    }

    private func retryLibrary() {
        Task {
            _ = await libraryViewModel.retry()
        }
    }
}
