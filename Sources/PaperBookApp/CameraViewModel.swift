import Combine
import PaperBook
import PaperBookCamera

@MainActor
final class CameraViewModel: ObservableObject {
    @Published private(set) var state: CameraPreviewState = .stopped
    @Published private(set) var captureState: LiveCaptureWorkflowState = .stopped
    @Published private(set) var latestAnalysisResult: LiveCaptureAnalysisResult?
    @Published private(set) var qualifyingSampleCount = 0
    @Published private(set) var storageFailureDetail: String?
    @Published private(set) var recognitionIssueDetail: String?
    @Published private(set) var completedCaptureCount = 0
    @Published private(set) var locksCameraControls = false

    let previewSource: any CameraPreviewSource
    let minimumConsecutiveQualifyingSamples: Int

    private let core: ApplicationCore
    private var observationTask: Task<Void, Never>?

    init(
        runtime: LibraryRuntime,
        service: CameraService = CameraService(),
        parameters: LiveCaptureProcessingParameters = .provisional(),
    ) {
        let core = ApplicationCore(
            runtime: runtime,
            cameraService: service,
            parameters: parameters,
        )

        self.core = core
        previewSource = core.previewSource
        minimumConsecutiveQualifyingSamples =
            parameters.minimumConsecutiveQualifyingSamples

        let snapshots = core.snapshots
        observationTask = Task { [weak self] in
            for await snapshot in snapshots {
                guard !Task.isCancelled else {
                    return
                }
                self?.apply(snapshot)
            }
        }
    }

    deinit {
        observationTask?.cancel()
    }

    func start() async {
        await core.start()
    }

    func pause() async {
        await core.pause()
    }

    func resume() async {
        await core.resume()
    }

    func stop() async {
        await core.stop()
    }

    func retry() async {
        await core.retry()
    }

    func shutdown() async {
        await core.shutdown()
    }

    private func apply(_ snapshot: ApplicationCoreSnapshot) {
        state = snapshot.cameraState
        captureState = snapshot.captureState
        latestAnalysisResult = snapshot.latestAnalysisResult
        qualifyingSampleCount = snapshot.qualifyingSampleCount
        storageFailureDetail = snapshot.storageFailureDetail
        recognitionIssueDetail = snapshot.recognitionIssueDetail
        completedCaptureCount = snapshot.completedCaptureCount
        locksCameraControls = snapshot.locksCameraControls
    }
}
