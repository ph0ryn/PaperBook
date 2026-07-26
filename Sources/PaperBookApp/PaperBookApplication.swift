import SwiftUI

@main
struct PaperBookApplication: App {
    @StateObject private var cameraViewModel = CameraViewModel()
    @StateObject private var libraryViewModel = LibraryViewModel()

    var body: some Scene {
        WindowGroup {
            PaperBookWorkspaceView(
                cameraViewModel: cameraViewModel,
                libraryViewModel: libraryViewModel,
            )
            .task {
                guard await libraryViewModel.start() else {
                    return
                }
                await cameraViewModel.start()
            }
            .onDisappear {
                Task {
                    await cameraViewModel.stop()
                }
            }
        }
        .defaultSize(width: 1120, height: 720)
    }
}
