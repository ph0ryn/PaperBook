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
                await cameraViewModel.start()
            }
            .task {
                await libraryViewModel.start()
            }
            .onReceive(libraryViewModel.$state) { state in
                guard case .ready = state else {
                    return
                }
                Task {
                    await cameraViewModel.enableAutomaticCapture()
                }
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
