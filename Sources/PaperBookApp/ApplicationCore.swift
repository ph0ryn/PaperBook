import Dispatch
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
    private let pageChangeDetector: PageChangeDetector
    private let parameters: LiveCaptureProcessingParameters

    private var workflow: LiveCaptureStateMachine
    private var postCaptureDelayGate: PostCaptureDelayGate
    private var cameraState: CameraPreviewState = .stopped
    private var cameraVideoSignalState: CameraVideoSignalState = .inactive
    private var captureSession: CaptureSession?
    private var recognitionIssueDetail: String?
    private var cameraSelectionIssueDetail: String?
    private var pageChangeEvaluationState: PageChangeEvaluationState?
    private var isPostCaptureDelayActive = false
    private var isCorrectionInProgress = false
    private var correctionIssueDetail: String?
    private var completedCaptureCount = 0
    private var completedCorrectionCount = 0
    private var automaticCaptureEnabled = false
    private var cameraDevices: [CameraDeviceDescriptor] = []
    private var selectedCameraDeviceID: String?
    private var isCameraConfigured = false
    private var frameAdmissionGate = CameraFrameAdmissionGate()
    private var frameBlockingOperationCount = 0
    private var wantsCameraFrames = false
    private var cameraObservationTask: Task<Void, Never>?
    private var cameraDeviceObservationTask: Task<Void, Never>?
    private var frameObservationTask: Task<Void, Never>?

    init(
        runtime: LibraryRuntime,
        cameraService: CameraService,
        parameters: LiveCaptureProcessingParameters,
        pageChangeParameters: PageChangeDetectionParameters,
    ) {
        let (snapshotStream, snapshotContinuation) = AsyncStream.makeStream(
            of: ApplicationCoreSnapshot.self,
            bufferingPolicy: .bufferingNewest(1),
        )

        self.runtime = runtime
        self.cameraService = cameraService
        self.parameters = parameters
        analyzer = LiveCaptureAnalyzer(parameters: parameters)
        pageChangeDetector = PageChangeDetector(
            parameters: pageChangeParameters,
        )
        postCaptureDelayGate = PostCaptureDelayGate(
            parameters: pageChangeParameters,
        )
        workflow = LiveCaptureStateMachine(parameters: parameters)
        previewSource = cameraService.previewSource
        self.snapshotStream = snapshotStream
        self.snapshotContinuation = snapshotContinuation

        snapshotContinuation.yield(
            ApplicationCoreSnapshot(
                cameraState: .stopped,
                cameraVideoSignalState: .inactive,
                captureState: .stopped,
                latestAnalysisResult: nil,
                qualifyingSampleCount: 0,
                storageFailureDetail: nil,
                recognitionIssueDetail: nil,
                cameraSelectionIssueDetail: nil,
                pageChangeEvaluationState: nil,
                isPostCaptureDelayActive: false,
                isCorrectionInProgress: false,
                correctionIssueDetail: nil,
                completedCaptureCount: 0,
                completedCorrectionCount: 0,
                automaticCaptureEnabled: false,
                cameraDevices: [],
                selectedCameraDeviceID: nil,
            ),
        )
    }

    deinit {
        cameraObservationTask?.cancel()
        cameraDeviceObservationTask?.cancel()
        frameObservationTask?.cancel()
        snapshotContinuation.finish()
    }

    func start() async {
        beginFrameBlockingOperation()
        wantsCameraFrames = true
        defer {
            endFrameBlockingOperation()
        }
        beginObservingCamera()

        guard await configureCameraIfNeeded() else {
            wantsCameraFrames = false
            return
        }

        recognitionIssueDetail = nil
        publishSnapshot()
        await cameraService.start()
    }

    func enableAutomaticCapture() {
        guard !automaticCaptureEnabled else {
            return
        }

        automaticCaptureEnabled = true
        publishSnapshot()
    }

    func selectCameraDevice(id: String) async {
        guard
            !snapshot.locksCameraSelection,
            id != selectedCameraDeviceID
        else {
            return
        }

        beginFrameBlockingOperation()
        defer {
            endFrameBlockingOperation()
        }

        let shouldResumeAnalysis = acceptsAnalysis
        if shouldResumeAnalysis {
            workflow.handle(.pause)
            publishSnapshot()
        }
        await analyzer.reset()

        do {
            try await cameraService.selectDevice(id: id)
            selectedCameraDeviceID = id
            cameraSelectionIssueDetail = nil
        } catch {
            cameraSelectionIssueDetail =
                ApplicationCoreErrorDescription.cameraSelection(error)
        }

        if shouldResumeAnalysis, workflow.state == .paused {
            workflow.handle(.resume)
            await analyzer.reset()
        }
        publishSnapshot()
    }

    func pause() async {
        guard !snapshot.locksCameraControls else {
            return
        }

        beginFrameBlockingOperation()
        wantsCameraFrames = false
        defer {
            endFrameBlockingOperation()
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

        beginFrameBlockingOperation()
        wantsCameraFrames = true
        defer {
            endFrameBlockingOperation()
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

        beginFrameBlockingOperation()
        wantsCameraFrames = false
        defer {
            endFrameBlockingOperation()
        }

        if !isTerminalCaptureState {
            workflow.handle(.stop)
            await analyzer.reset()
            await pageChangeDetector.clearReference()
            postCaptureDelayGate.reset()
            isPostCaptureDelayActive = false
            pageChangeEvaluationState = nil
            publishSnapshot()
        }
        await cameraService.stop()
    }

    func retry() async {
        beginFrameBlockingOperation()
        wantsCameraFrames = true
        defer {
            endFrameBlockingOperation()
        }
        beginObservingCamera()

        guard await configureCameraIfNeeded() else {
            wantsCameraFrames = false
            return
        }

        recognitionIssueDetail = nil
        publishSnapshot()
        await analyzer.reset()
        await cameraService.retry()
    }

    func shutdown() async {
        beginFrameBlockingOperation()
        wantsCameraFrames = false
        defer {
            endFrameBlockingOperation()
        }
        cameraObservationTask?.cancel()
        cameraObservationTask = nil
        cameraDeviceObservationTask?.cancel()
        cameraDeviceObservationTask = nil
        frameObservationTask?.cancel()
        frameObservationTask = nil

        if !isTerminalCaptureState, workflow.state != .savingOriginal {
            workflow.handle(.stop)
            await analyzer.reset()
            publishSnapshot()
        }
        await cameraService.stop()
        cameraState = .stopped
        publishSnapshot()
    }
}

private extension ApplicationCore {
    var snapshot: ApplicationCoreSnapshot {
        ApplicationCoreSnapshot(
            cameraState: cameraState,
            cameraVideoSignalState: cameraVideoSignalState,
            captureState: workflow.state,
            latestAnalysisResult: workflow.latestAnalysisResult,
            qualifyingSampleCount: workflow.qualifyingSampleCount,
            storageFailureDetail: workflow.storageFailureDetail,
            recognitionIssueDetail: recognitionIssueDetail,
            cameraSelectionIssueDetail: cameraSelectionIssueDetail,
            pageChangeEvaluationState: pageChangeEvaluationState,
            isPostCaptureDelayActive: isPostCaptureDelayActive,
            isCorrectionInProgress: isCorrectionInProgress,
            correctionIssueDetail: correctionIssueDetail,
            completedCaptureCount: completedCaptureCount,
            completedCorrectionCount: completedCorrectionCount,
            automaticCaptureEnabled: automaticCaptureEnabled,
            cameraDevices: cameraDevices,
            selectedCameraDeviceID: selectedCameraDeviceID,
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

        if cameraDeviceObservationTask == nil {
            let snapshots = cameraService.deviceSnapshots
            cameraDeviceObservationTask = Task { [weak self] in
                for await snapshot in snapshots {
                    guard !Task.isCancelled else {
                        return
                    }
                    await self?.receiveCameraDeviceSnapshot(snapshot)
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
            if cameraVideoSignalState == .inactive
                || previousState.deviceName != state.deviceName
            {
                cameraVideoSignalState = .waitingForFrames
            }
            if case .interrupted = previousState, workflow.state == .paused {
                await analyzer.reset()
                workflow.handle(.resume)
            }
            updateFrameAdmission()
        case .interrupted:
            cameraVideoSignalState = .inactive
            frameAdmissionGate.close()
            if acceptsAnalysis {
                workflow.handle(.pause)
                await analyzer.reset()
            }
        case .unavailable:
            cameraVideoSignalState = .inactive
            frameAdmissionGate.close()
            if acceptsAnalysis || workflow.state == .paused {
                workflow.handle(.stop)
                await analyzer.reset()
            }
        case .stopped, .waitingForPermission, .starting, .paused:
            cameraVideoSignalState = .inactive
            frameAdmissionGate.close()
        }

        publishSnapshot()
    }

    func receiveCameraDeviceSnapshot(
        _ snapshot: CameraDeviceSnapshot,
    ) {
        cameraDevices = snapshot.devices
        selectedCameraDeviceID = snapshot.selectedDeviceID
        publishSnapshot()
    }
}

private extension ApplicationCore {
    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func receive(_ frame: CameraAnalysisFrame) async {
        guard frame.deviceID == selectedCameraDeviceID else {
            return
        }
        guard case .running = cameraState else {
            return
        }

        let nextSignalState: CameraVideoSignalState =
            frame.hasImageSignal ? .receivingFrames : .blankFrames
        if cameraVideoSignalState != nextSignalState {
            cameraVideoSignalState = nextSignalState
            publishSnapshot()
        }

        guard frame.hasImageSignal, automaticCaptureEnabled else {
            return
        }
        guard
            let admissionTicket = frameAdmissionGate.issueTicket(
                frameTimestampMilliseconds: frame.timestampMilliseconds,
            )
        else {
            return
        }

        if workflow.state == .waitingForChange {
            await evaluatePageChange(
                frame,
                admissionTicket: admissionTicket,
            )
            return
        }
        guard !isTerminalCaptureState else {
            return
        }

        if workflow.state == .stopped {
            guard
                await beginCaptureFlow(
                    frame: frame,
                    admissionTicket: admissionTicket,
                )
            else {
                return
            }
        }

        guard admits(frame, ticket: admissionTicket) else {
            return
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
            guard
                admits(frame, ticket: admissionTicket),
                workflow.currentGeneration == generation
            else {
                return
            }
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
                guard let observation = result.observation else {
                    failRequestedCapture(
                        generation: commandGeneration,
                        detail: "PaperBook could not prepare duplicate-page protection.",
                    )
                    return
                }

                do {
                    if completedCaptureCount > 0 {
                        let duplicateEvaluation =
                            try await pageChangeDetector.evaluate(
                                frame.image,
                                quadrilateral: observation.quadrilateral,
                                observedAtMilliseconds:
                                observedAtMilliseconds,
                            )
                        guard
                            duplicateEvaluation.state == .changeConfirmed
                        else {
                            workflow.handle(
                                .captureCandidateRejected(
                                    generation: commandGeneration,
                                ),
                            )
                            pageChangeEvaluationState =
                                duplicateEvaluation.state
                            publishSnapshot()
                            return
                        }
                    }
                    try await pageChangeDetector.setReference(
                        frame.image,
                        quadrilateral: observation.quadrilateral,
                    )
                } catch {
                    failRequestedCapture(
                        generation: commandGeneration,
                        detail: "PaperBook could not prepare duplicate-page protection: "
                            + ApplicationCoreErrorDescription.describe(error),
                    )
                    return
                }
                guard
                    admits(frame, ticket: admissionTicket),
                    workflow.currentGeneration == commandGeneration,
                    workflow.state == .captureRequested
                else {
                    failRequestedCapture(
                        generation: commandGeneration,
                        detail: "The camera changed before the photo could be taken.",
                    )
                    return
                }
                await captureOriginal(generation: commandGeneration)
            }
        } catch {
            guard admits(frame, ticket: admissionTicket) else {
                return
            }
            await resetAnalysisAfterFailure(
                detail: "Document recognition failed and will retry: "
                    + ApplicationCoreErrorDescription.describe(error),
            )
        }
    }

    func beginCaptureFlow(
        frame: CameraAnalysisFrame,
        admissionTicket: CameraFrameAdmissionTicket,
    ) async -> Bool {
        await analyzer.reset()
        await pageChangeDetector.clearReference()
        guard admits(frame, ticket: admissionTicket) else {
            return false
        }
        pageChangeEvaluationState = nil
        postCaptureDelayGate.reset()
        isPostCaptureDelayActive = false
        workflow.handle(.start)
        recognitionIssueDetail = nil
        publishSnapshot()
        return true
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

        let capturedAtUptimeMilliseconds = UInt64(
            DispatchTime.now().uptimeNanoseconds / 1_000_000,
        )
        postCaptureDelayGate.recordCaptureSuccess(
            at: capturedAtUptimeMilliseconds,
        )
        isPostCaptureDelayActive = true
        workflow.handle(.photoCaptured(generation: generation))
        guard
            workflow.currentGeneration == generation,
            workflow.state == .savingOriginal
        else {
            return
        }
        publishSnapshot()

        let captureSession: CaptureSession
        do {
            if let existingSession = self.captureSession {
                captureSession = existingSession
            } else {
                let newSession = try await runtime.beginCaptureSession()
                self.captureSession = newSession
                captureSession = newSession
            }
        } catch {
            workflow.handle(
                .durableCommitFailed(
                    generation: generation,
                    detail: "The local capture session could not be created: "
                        + ApplicationCoreErrorDescription.describe(error),
                ),
            )
            publishSnapshot()
            return
        }

        let request = OriginalCaptureRequest(
            sessionID: captureSession.id,
            captureSequence: Int64(clamping: completedCaptureCount),
            capturedAt: photo.capturedAt,
            fileType: photo.fileType,
            encodedImage: photo.encodedImage,
        )

        let original: OriginalCommitResult
        do {
            original = try await runtime.commitOriginal(request)
        } catch {
            workflow.handle(
                .durableCommitFailed(
                    generation: generation,
                    detail: ApplicationCoreErrorDescription.describe(error),
                ),
            )
            publishSnapshot()
            return
        }

        workflow.handle(.durableCommitSucceeded(generation: generation))
        guard workflow.state == .waitingForChange else {
            return
        }
        completedCaptureCount += 1
        pageChangeEvaluationState = nil
        isCorrectionInProgress = true
        correctionIssueDetail = nil
        publishSnapshot()

        do {
            _ = try await runtime.createCorrectedImage(
                from: original,
                originalData: photo.encodedImage,
            )
            completedCorrectionCount += 1
        } catch {
            correctionIssueDetail =
                "The original is safe, but its corrected image could not be saved: "
                    + ApplicationCoreErrorDescription.describe(error)
        }
        isCorrectionInProgress = false
        publishSnapshot()
    }

    func publishSnapshot() {
        snapshotContinuation.yield(snapshot)
    }

    func beginFrameBlockingOperation() {
        frameBlockingOperationCount += 1
        frameAdmissionGate.close()
    }

    func endFrameBlockingOperation() {
        precondition(frameBlockingOperationCount > 0)
        frameBlockingOperationCount -= 1
        updateFrameAdmission()
    }

    func updateFrameAdmission() {
        guard
            frameBlockingOperationCount == 0,
            wantsCameraFrames,
            case .running = cameraState
        else {
            frameAdmissionGate.close()
            return
        }

        let currentUptimeMilliseconds = Int64(
            clamping: DispatchTime.now().uptimeNanoseconds / 1_000_000,
        )
        frameAdmissionGate.open(
            notBeforeTimestampMilliseconds: currentUptimeMilliseconds,
        )
    }

    func admits(
        _ frame: CameraAnalysisFrame,
        ticket: CameraFrameAdmissionTicket,
    ) -> Bool {
        guard
            frameAdmissionGate.accepts(ticket),
            automaticCaptureEnabled,
            frame.deviceID == selectedCameraDeviceID,
            case .running = cameraState,
            frame.hasImageSignal
        else {
            return false
        }

        return true
    }
}

private extension ApplicationCore {
    func evaluatePageChange(
        _ frame: CameraAnalysisFrame,
        admissionTicket: CameraFrameAdmissionTicket,
    ) async {
        guard frame.timestampMilliseconds >= 0 else {
            await resetPageChangeAfterFailure(
                detail: "The camera supplied an invalid frame timestamp.",
            )
            return
        }

        let generation = workflow.currentGeneration
        let observedAtMilliseconds = UInt64(frame.timestampMilliseconds)

        guard !isCorrectionInProgress else {
            return
        }
        guard
            postCaptureDelayGate.admitsEvaluation(
                at: observedAtMilliseconds,
            )
        else {
            if !isPostCaptureDelayActive {
                isPostCaptureDelayActive = true
                publishSnapshot()
            }
            return
        }
        if isPostCaptureDelayActive {
            isPostCaptureDelayActive = false
            publishSnapshot()
        }

        do {
            let result = try await analyzer.analyze(frame.image)
            guard
                admits(frame, ticket: admissionTicket),
                workflow.currentGeneration == generation,
                workflow.state == .waitingForChange
            else {
                return
            }

            guard case let .ready(observation) = result else {
                await pageChangeDetector.resetChangeTracking()
                pageChangeEvaluationState = .indeterminate(
                    result == .noDocument
                        ? .documentNotDetected
                        : .candidateUnstable,
                )
                publishSnapshot()
                return
            }

            let evaluation = try await pageChangeDetector.evaluate(
                frame.image,
                quadrilateral: observation.quadrilateral,
                observedAtMilliseconds: observedAtMilliseconds,
            )
            guard
                admits(frame, ticket: admissionTicket),
                workflow.currentGeneration == generation,
                workflow.state == .waitingForChange
            else {
                return
            }

            recognitionIssueDetail = nil
            pageChangeEvaluationState = evaluation.state
            if evaluation.state == .changeConfirmed {
                workflow.handle(
                    .pageChangeConfirmed(generation: generation),
                )
                await analyzer.reset()
                pageChangeEvaluationState = nil
            }
            publishSnapshot()
        } catch {
            guard admits(frame, ticket: admissionTicket) else {
                return
            }
            await resetPageChangeAfterFailure(
                detail: "Page-change detection failed and will retry: "
                    + ApplicationCoreErrorDescription.describe(error),
            )
        }
    }

    func resetPageChangeAfterFailure(detail: String) async {
        recognitionIssueDetail = detail
        pageChangeEvaluationState = .indeterminate(.candidateUnstable)
        await analyzer.reset()
        await pageChangeDetector.resetChangeTracking()
        publishSnapshot()
    }

    func failRequestedCapture(
        generation: UInt64,
        detail: String,
    ) {
        workflow.handle(
            .photoCaptureFailed(
                generation: generation,
                detail: detail,
            ),
        )
        publishSnapshot()
    }
}

private extension LiveCaptureAnalysisResult {
    var observation: LiveCaptureObservation? {
        switch self {
        case .noDocument:
            nil
        case let .adjusting(observation, _), let .ready(observation):
            observation
        }
    }
}
