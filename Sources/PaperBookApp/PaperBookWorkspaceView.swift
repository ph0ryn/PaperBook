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
    }

    private var cameraContent: some View {
        ZStack {
            Color.black

            CameraPreviewView(source: cameraViewModel.previewSource)

            VStack(spacing: 0) {
                HStack {
                    CameraStatusBadge(status: cameraStatus)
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
        .accessibilityLabel("Built-in camera preview")
    }

    private var cameraStatus: CameraStatusDescriptor {
        guard libraryViewModel.allowsCameraPreview else {
            return CameraStatusDescriptor(libraryState: libraryViewModel.state)
        }
        return CameraStatusDescriptor(cameraState: cameraViewModel.state)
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
