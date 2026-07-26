import Combine
import PaperBook
import PaperBookCamera

@MainActor
final class CameraViewModel: ObservableObject {
    @Published private(set) var state: CameraPreviewState = .stopped

    let previewSource: any CameraPreviewSource

    private let service: CameraService
    private var observationTask: Task<Void, Never>?

    init(service: CameraService = CameraService()) {
        self.service = service
        previewSource = service.previewSource

        let states = service.states
        observationTask = Task { [weak self] in
            for await state in states {
                guard !Task.isCancelled else {
                    return
                }
                self?.state = state
            }
        }
    }

    deinit {
        observationTask?.cancel()
    }

    func start() async {
        await service.start()
    }

    func pause() async {
        await service.pause()
    }

    func resume() async {
        await service.resume()
    }

    func stop() async {
        await service.stop()
    }

    func retry() async {
        await service.retry()
    }
}
