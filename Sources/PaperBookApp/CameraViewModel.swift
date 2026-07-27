import Combine
import PaperBook
import PaperBookCamera

@MainActor
final class CameraViewModel: ObservableObject {
    @Published private(set) var state: CameraPreviewState = .stopped
    @Published private(set) var videoSignalState: CameraVideoSignalState = .inactive
    @Published private(set) var captureState: LiveCaptureWorkflowState = .stopped
    @Published private(set) var latestAnalysisResult: LiveCaptureAnalysisResult?
    @Published private(set) var qualifyingSampleCount = 0
    @Published private(set) var storageFailureDetail: String?
    @Published private(set) var recognitionIssueDetail: String?
    @Published private(set) var cameraSelectionIssueDetail: String?
    @Published private(set) var pageChangeEvaluationState:
        PageChangeEvaluationState?
    @Published private(set) var isPostCaptureDelayActive = false
    @Published private(set) var isCorrectionInProgress = false
    @Published private(set) var correctionIssueDetail: String?
    @Published private(set) var completedCaptureCount = 0
    @Published private(set) var completedCorrectionCount = 0
    @Published private(set) var automaticCaptureEnabled = false
    @Published private(set) var cameraDevices: [CameraDeviceDescriptor] = []
    @Published private(set) var selectedCameraDeviceID: String?
    @Published private(set) var locksCameraControls = false
    @Published private(set) var locksCameraSelection = false

    let previewSource: any CameraPreviewSource
    let minimumConsecutiveQualifyingSamples: Int
    let minimumConsecutiveChangedSamples: Int

    private let core: ApplicationCore
    private var observationTask: Task<Void, Never>?

    init(
        runtime: LibraryRuntime,
        service: CameraService = CameraService(),
        parameters: LiveCaptureProcessingParameters = .provisional(),
        pageChangeParameters: PageChangeDetectionParameters = .provisional(),
    ) {
        let core = ApplicationCore(
            runtime: runtime,
            cameraService: service,
            parameters: parameters,
            pageChangeParameters: pageChangeParameters,
        )

        self.core = core
        previewSource = core.previewSource
        minimumConsecutiveQualifyingSamples =
            parameters.minimumConsecutiveQualifyingSamples
        minimumConsecutiveChangedSamples =
            pageChangeParameters.minimumConsecutiveChangedSamples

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

    func enableAutomaticCapture() async {
        await core.enableAutomaticCapture()
    }

    func selectCameraDevice(id: String) async {
        await core.selectCameraDevice(id: id)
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
        videoSignalState = snapshot.cameraVideoSignalState
        captureState = snapshot.captureState
        latestAnalysisResult = snapshot.latestAnalysisResult
        qualifyingSampleCount = snapshot.qualifyingSampleCount
        storageFailureDetail = snapshot.storageFailureDetail
        recognitionIssueDetail = snapshot.recognitionIssueDetail
        cameraSelectionIssueDetail = snapshot.cameraSelectionIssueDetail
        pageChangeEvaluationState = snapshot.pageChangeEvaluationState
        isPostCaptureDelayActive = snapshot.isPostCaptureDelayActive
        isCorrectionInProgress = snapshot.isCorrectionInProgress
        correctionIssueDetail = snapshot.correctionIssueDetail
        completedCaptureCount = snapshot.completedCaptureCount
        completedCorrectionCount = snapshot.completedCorrectionCount
        automaticCaptureEnabled = snapshot.automaticCaptureEnabled
        cameraDevices = snapshot.cameraDevices
        selectedCameraDeviceID = snapshot.selectedCameraDeviceID
        locksCameraControls = snapshot.locksCameraControls
        locksCameraSelection = snapshot.locksCameraSelection
    }
}
