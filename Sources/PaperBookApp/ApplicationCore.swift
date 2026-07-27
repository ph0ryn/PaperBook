import Foundation
import PaperBook
import PaperBookCamera
import PaperBookVision

actor ApplicationCore {
    nonisolated let previewSource: any CameraPreviewSource

    nonisolated var snapshots: AsyncStream<ApplicationCoreSnapshot> {
        snapshotStream
    }

    private nonisolated let snapshotStream: AsyncStream<ApplicationCoreSnapshot>
    private let snapshotContinuation:
        AsyncStream<ApplicationCoreSnapshot>.Continuation
    private let runtime: LibraryRuntime
    private let cameraService: CameraService
    private let analyzer: LiveCaptureAnalyzer
    private let parameters: LiveCaptureProcessingParameters

    private var workflow: LiveCaptureStateMachine
    private var cameraState: CameraPreviewState = .stopped
    private var captureSession: CaptureSession?
    private var recognitionIssueDetail: String?
    private var completedCaptureCount = 0
    private var isCameraConfigured = false
    private var cameraObservationTask: Task<Void, Never>?
    private var frameObservationTask: Task<Void, Never>?

    init(
        runtime: LibraryRuntime,
        cameraService: CameraService,
        parameters: LiveCaptureProcessingParameters,
    ) {
        let (snapshotStream, snapshotContinuation) = AsyncStream.makeStream(
            of: ApplicationCoreSnapshot.self,
            bufferingPolicy: .bufferingNewest(1),
        )

        self.runtime = runtime
        self.cameraService = cameraService
        self.parameters = parameters
        analyzer = LiveCaptureAnalyzer(parameters: parameters)
        workflow = LiveCaptureStateMachine(parameters: parameters)
        previewSource = cameraService.previewSource
        self.snapshotStream = snapshotStream
        self.snapshotContinuation = snapshotContinuation

        snapshotContinuation.yield(
            ApplicationCoreSnapshot(
                cameraState: .stopped,
                captureState: .stopped,
                latestAnalysisResult: nil,
                qualifyingSampleCount: 0,
                storageFailureDetail: nil,
                recognitionIssueDetail: nil,
                completedCaptureCount: 0,
            ),
        )
    }

    deinit {
        cameraObservationTask?.cancel()
        frameObservationTask?.cancel()
        snapshotContinuation.finish()
    }

    func start() async {
        beginObservingCamera()

        guard await configureCameraIfNeeded() else {
            return
        }

        recognitionIssueDetail = nil
        publishSnapshot()
        await cameraService.start()
    }

    func pause() async {
        guard !snapshot.locksCameraControls else {
            return
        }

        if !isTerminalCaptureState {
            workflow.handle(.pause)
            await analyzer.reset()
            publishSnapshot()
        }
        await cameraService.pause()
    }

    func resume() async {
        guard !snapshot.locksCameraControls else {
            return
        }

        if !isTerminalCaptureState {
            workflow.handle(.resume)
            await analyzer.reset()
            publishSnapshot()
        }
        await cameraService.resume()
    }

    func stop() async {
        guard !snapshot.locksCameraControls else {
            return
        }

        if !isTerminalCaptureState {
            workflow.handle(.stop)
            await analyzer.reset()
            publishSnapshot()
        }
        await cameraService.stop()
    }

    func retry() async {
        beginObservingCamera()

        guard await configureCameraIfNeeded() else {
            return
        }

        recognitionIssueDetail = nil
        publishSnapshot()
        await analyzer.reset()
        await cameraService.retry()
    }

    func shutdown() async {
        cameraObservationTask?.cancel()
        cameraObservationTask = nil
        frameObservationTask?.cancel()
        frameObservationTask = nil

        if !isTerminalCaptureState, workflow.state != .savingOriginal {
            workflow.handle(.stop)
            await analyzer.reset()
            publishSnapshot()
        }
        await cameraService.stop()
    }
}

private extension ApplicationCore {
    var snapshot: ApplicationCoreSnapshot {
        ApplicationCoreSnapshot(
            cameraState: cameraState,
            captureState: workflow.state,
            latestAnalysisResult: workflow.latestAnalysisResult,
            qualifyingSampleCount: workflow.qualifyingSampleCount,
            storageFailureDetail: workflow.storageFailureDetail,
            recognitionIssueDetail: recognitionIssueDetail,
            completedCaptureCount: completedCaptureCount,
        )
    }

    var isTerminalCaptureState: Bool {
        switch workflow.state {
        case .captureFailed, .waitingForChange, .storagePaused:
            true
        case .searching, .adjusting, .stabilizing, .captureRequested,
             .savingOriginal, .paused, .stopped:
            false
        }
    }

    var acceptsAnalysis: Bool {
        switch workflow.state {
        case .searching, .adjusting, .stabilizing:
            true
        case .captureRequested, .captureFailed, .savingOriginal,
             .waitingForChange, .storagePaused, .paused, .stopped:
            false
        }
    }

    func beginObservingCamera() {
        if cameraObservationTask == nil {
            let states = cameraService.states
            cameraObservationTask = Task { [weak self] in
                for await state in states {
                    guard !Task.isCancelled else {
                        return
                    }
                    await self?.receiveCameraState(state)
                }
            }
        }

        if frameObservationTask == nil {
            let frames = cameraService.frames
            frameObservationTask = Task { [weak self] in
                for await frame in frames {
                    guard !Task.isCancelled else {
                        return
                    }
                    await self?.receive(frame)
                }
            }
        }
    }

    func configureCameraIfNeeded() async -> Bool {
        guard !isCameraConfigured else {
            return true
        }

        let interval = Int64(clamping: parameters.analysisIntervalMilliseconds)
        guard interval > 0 else {
            recognitionIssueDetail =
                "The automatic capture analysis interval is not supported."
            publishSnapshot()
            return false
        }

        do {
            try await cameraService.configure(
                analysisIntervalMilliseconds: interval,
            )
            isCameraConfigured = true
            return true
        } catch {
            recognitionIssueDetail =
                ApplicationCoreErrorDescription.describe(error)
            publishSnapshot()
            return false
        }
    }

    func receiveCameraState(_ state: CameraPreviewState) async {
        let previousState = cameraState
        cameraState = state

        switch state {
        case .running:
            if case .interrupted = previousState, workflow.state == .paused {
                await analyzer.reset()
                workflow.handle(.resume)
            }
        case .interrupted:
            if acceptsAnalysis {
                workflow.handle(.pause)
                await analyzer.reset()
            }
        case .unavailable:
            if acceptsAnalysis || workflow.state == .paused {
                workflow.handle(.stop)
                await analyzer.reset()
            }
        case .stopped, .waitingForPermission, .starting, .paused:
            break
        }

        publishSnapshot()
    }
}

private extension ApplicationCore {
    func receive(_ frame: CameraAnalysisFrame) async {
        guard case .running = cameraState, !isTerminalCaptureState else {
            return
        }

        if workflow.state == .stopped {
            guard await beginCaptureFlow() else {
                return
            }
        }

        guard acceptsAnalysis else {
            return
        }
        guard frame.timestampMilliseconds >= 0 else {
            await resetAnalysisAfterFailure(
                detail: "The camera supplied an invalid frame timestamp.",
            )
            return
        }

        let generation = workflow.currentGeneration
        let observedAtMilliseconds = UInt64(frame.timestampMilliseconds)

        do {
            let result = try await analyzer.analyze(frame.image)
            recognitionIssueDetail = nil
            let command = workflow.handle(
                .analysis(
                    LiveCaptureAnalysisSample(
                        generation: generation,
                        observedAtMilliseconds: observedAtMilliseconds,
                        result: result,
                    ),
                ),
            )
            publishSnapshot()

            if case let .captureOriginal(commandGeneration) = command {
                await captureOriginal(generation: commandGeneration)
            }
        } catch {
            await resetAnalysisAfterFailure(
                detail: "Document recognition failed and will retry: "
                    + ApplicationCoreErrorDescription.describe(error),
            )
        }
    }

    func beginCaptureFlow() async -> Bool {
        do {
            captureSession = try await runtime.beginSinglePageCaptureSession()
            await analyzer.reset()
            workflow.handle(.start)
            recognitionIssueDetail = nil
            publishSnapshot()
            return true
        } catch {
            recognitionIssueDetail =
                "Automatic capture could not create its local session: "
                    + ApplicationCoreErrorDescription.describe(error)
            publishSnapshot()
            return false
        }
    }

    func resetAnalysisAfterFailure(detail: String) async {
        recognitionIssueDetail = detail
        if acceptsAnalysis {
            workflow.handle(.pause)
            workflow.handle(.resume)
        }
        await analyzer.reset()
        publishSnapshot()
    }

    func captureOriginal(generation: UInt64) async {
        let photo: CameraCapturedPhoto
        do {
            photo = try await cameraService.capturePhoto()
        } catch {
            workflow.handle(
                .photoCaptureFailed(
                    generation: generation,
                    detail:
                    ApplicationCoreErrorDescription.cameraCapture(error),
                ),
            )
            publishSnapshot()
            return
        }

        workflow.handle(.photoCaptured(generation: generation))
        guard
            workflow.currentGeneration == generation,
            workflow.state == .savingOriginal,
            let captureSession
        else {
            return
        }
        publishSnapshot()

        let request = OriginalCaptureRequest(
            sessionID: captureSession.id,
            captureSequence: 0,
            capturedAt: photo.capturedAt,
            fileType: photo.fileType,
            encodedImage: photo.encodedImage,
        )

        do {
            _ = try await runtime.commitOriginal(request)
            workflow.handle(.durableCommitSucceeded(generation: generation))
            guard workflow.state == .waitingForChange else {
                return
            }
            completedCaptureCount += 1
        } catch {
            workflow.handle(
                .durableCommitFailed(
                    generation: generation,
                    detail: ApplicationCoreErrorDescription.describe(error),
                ),
            )
        }
        publishSnapshot()
    }

    func publishSnapshot() {
        snapshotContinuation.yield(snapshot)
    }
}
