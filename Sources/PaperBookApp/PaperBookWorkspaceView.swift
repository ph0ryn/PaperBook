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
    }

    private var cameraContent: some View {
        ZStack {
            Color.black

            CameraPreviewView(source: cameraViewModel.previewSource)

            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 12) {
                        CameraStatusBadge(status: cameraStatus)

                        if libraryViewModel.allowsCameraPreview {
                            LiveCaptureStatusBadge(status: liveCaptureStatus)
                        }
                    }
                    Spacer()
                }

                Spacer()

                if !cameraStatus.isLive {
                    CameraStatusMessage(status: cameraStatus)
                        .padding(.bottom, 28)
                }

                CameraControls(
                    cameraState: cameraViewModel.state,
                    isLibraryReady: libraryViewModel.allowsCameraPreview,
                    actionsLocked: cameraViewModel.locksCameraControls,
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
        .accessibilityLabel("Built-in camera preview and automatic capture")
    }

    private var cameraStatus: CameraStatusDescriptor {
        guard libraryViewModel.allowsCameraPreview else {
            return CameraStatusDescriptor(libraryState: libraryViewModel.state)
        }
        return CameraStatusDescriptor(cameraState: cameraViewModel.state)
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
            guard await libraryViewModel.retry() else {
                return
            }
            await cameraViewModel.start()
        }
    }
}
