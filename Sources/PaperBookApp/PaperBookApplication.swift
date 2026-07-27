import SwiftUI

@main
struct PaperBookApplication: App {
    @StateObject private var cameraViewModel: CameraViewModel
    @StateObject private var libraryViewModel: LibraryViewModel

    init() {
        let runtime = LibraryRuntime()
        _cameraViewModel = StateObject(
            wrappedValue: CameraViewModel(runtime: runtime),
        )
        _libraryViewModel = StateObject(
            wrappedValue: LibraryViewModel(runtime: runtime),
        )
    }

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
                    await cameraViewModel.shutdown()
                }
            }
        }
        .defaultSize(width: 1120, height: 720)
    }
}
