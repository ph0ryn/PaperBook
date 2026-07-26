@preconcurrency import AVFoundation
import Dispatch
import Foundation
import PaperBook

public actor CameraService {
    public nonisolated let previewSource: any CameraPreviewSource

    public nonisolated var states: AsyncStream<CameraPreviewState> {
        stateStream
    }

    public nonisolated var frames: AsyncStream<CameraAnalysisFrame> {
        frameStream
    }

    private nonisolated let stateStream: AsyncStream<CameraPreviewState>
    private let stateContinuation: AsyncStream<CameraPreviewState>.Continuation
    private nonisolated let frameStream: AsyncStream<CameraAnalysisFrame>
    private let frameContinuation: AsyncStream<CameraAnalysisFrame>.Continuation
    private let sessionQueue = DispatchSerialQueue(label: "com.ph0ryn.paperbook.camera-session")
    private let videoDelegateQueue = DispatchQueue(
        label: "com.ph0ryn.paperbook.camera-video-delegate",
    )
    private let photoDelegateQueue = DispatchQueue(
        label: "com.ph0ryn.paperbook.camera-photo-delegate",
    )
    private let captureSession: AVCaptureSession
    private let authorization: CameraAuthorizationClient

    private var lifecycle = CameraLifecycle()
    private var analysisIntervalMilliseconds: Int64?
    private var activeVideoInput: AVCaptureDeviceInput?
    private var activeVideoOutput: AVCaptureVideoDataOutput?
    private var activePhotoOutput: AVCapturePhotoOutput?
    private var activeVideoDelegate: CameraVideoFrameDelegate?
    private var photoCaptureTracker = CameraPhotoCaptureTracker()
    private var pendingPhotoCapture: PendingPhotoCapture?
    private var observerTokens: [NSObjectProtocol] = []

    public nonisolated var unownedExecutor: UnownedSerialExecutor {
        sessionQueue.asUnownedSerialExecutor()
    }

    public init() {
        self.init(authorization: .live)
    }

    init(authorization: CameraAuthorizationClient) {
        let captureSession = AVCaptureSession()
        let (stateStream, stateContinuation) = AsyncStream.makeStream(
            of: CameraPreviewState.self,
            bufferingPolicy: .bufferingNewest(1),
        )
        let (frameStream, frameContinuation) = AsyncStream.makeStream(
            of: CameraAnalysisFrame.self,
            bufferingPolicy: .bufferingNewest(1),
        )

        self.captureSession = captureSession
        self.authorization = authorization
        self.stateStream = stateStream
        self.stateContinuation = stateContinuation
        self.frameStream = frameStream
        self.frameContinuation = frameContinuation
        previewSource = DefaultCameraPreviewSource(session: captureSession)

        stateContinuation.yield(.stopped)
    }

    deinit {
        for observerToken in observerTokens {
            NotificationCenter.default.removeObserver(observerToken)
        }
        activeVideoDelegate?.invalidate()
        stateContinuation.finish()
        frameContinuation.finish()
    }

    public func configure(
        analysisIntervalMilliseconds: Int64,
    ) throws {
        guard analysisIntervalMilliseconds > 0 else {
            throw CameraAnalysisConfigurationError.intervalMustBePositive
        }
        guard lifecycle.state == .stopped else {
            throw CameraAnalysisConfigurationError.cameraMustBeStopped
        }

        self.analysisIntervalMilliseconds =
            analysisIntervalMilliseconds
    }

    public func start() async {
        await beginStart(isRetry: false)
    }

    public func pause() async {
        let previousState = lifecycle.state
        guard let operationGeneration = lifecycle.beginPause() else {
            return
        }

        cancelPendingPhotoCapture(
            detail: "The photo capture was cancelled because the camera paused.",
        )
        if captureSession.isRunning {
            captureSession.stopRunning()
        }

        _ = lifecycle.completePause(
            operationGeneration: operationGeneration,
        )
        publishStateIfChanged(from: previousState)
    }

    public func resume() async {
        let previousState = lifecycle.state
        guard let operationGeneration = lifecycle.beginResume() else {
            return
        }

        publishStateIfChanged(from: previousState)
        startConfiguredSession(operationGeneration: operationGeneration)
    }

    public func stop() async {
        let previousState = lifecycle.state
        let operationGeneration = lifecycle.beginStop()

        resetCapturePipeline()
        _ = lifecycle.completeStop(
            operationGeneration: operationGeneration,
        )
        publishStateIfChanged(from: previousState)
    }

    public func retry() async {
        await beginStart(isRetry: true)
    }

    public func capturePhoto() async throws -> CameraCapturedPhoto {
        guard
            case .running = lifecycle.state,
            captureSession.isRunning
        else {
            throw CameraCaptureError.sessionNotRunning
        }
        guard photoCaptureTracker.requestID == nil else {
            throw CameraCaptureError.captureAlreadyInFlight
        }
        guard
            let activePhotoOutput,
            activePhotoOutput.captureReadiness == .ready
        else {
            throw CameraCaptureError.photoOutputNotReady
        }

        let (settings, fileType) = try makePhotoSettings(
            for: activePhotoOutput,
        )
        let requestID = settings.uniqueID

        return try await withCheckedThrowingContinuation { continuation in
            let delegate = CameraPhotoCaptureDelegate(
                requestID: requestID,
                expectedFileType: fileType,
                callbackQueue: photoDelegateQueue,
            ) { [weak self] requestID, result in
                Task {
                    await self?.completePhotoCapture(
                        requestID: requestID,
                        result: result,
                    )
                }
            }

            guard photoCaptureTracker.begin(requestID: requestID) else {
                continuation.resume(
                    throwing: CameraCaptureError
                        .captureAlreadyInFlight,
                )
                return
            }

            pendingPhotoCapture = PendingPhotoCapture(
                requestID: requestID,
                delegate: delegate,
                continuation: continuation,
            )
            activePhotoOutput.capturePhoto(
                with: settings,
                delegate: delegate,
            )
        }
    }
}

private extension CameraService {
    private func beginStart(isRetry: Bool) async {
        guard lifecycle.canBeginStart(isRetry: isRetry) else {
            return
        }

        ensureSessionObservers()

        let decision = CameraAuthorizationDecision.evaluate(
            authorization.status(),
        )
        let phase: CameraStartPhase =
            switch decision {
            case .proceed:
                .starting
            case .request:
                .waitingForPermission
            case let .unavailable(reason):
                .unavailable(reason)
            }

        let previousState = lifecycle.state
        guard
            let operationGeneration = lifecycle.beginStart(
                phase: phase,
                isRetry: isRetry,
            )
        else {
            return
        }

        if isRetry {
            resetCapturePipeline()
        }
        publishStateIfChanged(from: previousState)

        switch decision {
        case .proceed:
            startFreshSession(operationGeneration: operationGeneration)
        case .request:
            let granted = await authorization.requestAccess()
            guard lifecycle.isCurrentRunningOperation(operationGeneration) else {
                return
            }

            guard granted else {
                let reason =
                    CameraAuthorizationDecision
                        .unavailableReasonAfterDeniedRequest(
                            status: authorization.status(),
                        )
                transitionToUnavailable(
                    reason,
                    operationGeneration: operationGeneration,
                )
                return
            }

            let permissionState = lifecycle.state
            guard
                lifecycle.proceedToStarting(
                    operationGeneration: operationGeneration,
                )
            else {
                return
            }
            publishStateIfChanged(from: permissionState)
            startFreshSession(operationGeneration: operationGeneration)
        case .unavailable:
            break
        }
    }

    private func startFreshSession(operationGeneration: UInt64) {
        do {
            let deviceName = try configureBuiltInCamera()
            guard
                lifecycle.recordConfiguredDevice(
                    name: deviceName,
                    operationGeneration: operationGeneration,
                )
            else {
                resetCapturePipeline()
                return
            }
            startConfiguredSession(operationGeneration: operationGeneration)
        } catch let error as CameraConfigurationError {
            transitionToUnavailable(
                error.reason,
                operationGeneration: operationGeneration,
            )
        } catch {
            transitionToUnavailable(
                .configurationFailed(
                    detail: "The built-in camera could not be configured.",
                ),
                operationGeneration: operationGeneration,
            )
        }
    }

    private func configureBuiltInCamera() throws -> String {
        guard let analysisIntervalMilliseconds else {
            throw CameraConfigurationError(
                reason: .configurationFailed(
                    detail: "The analysis interval must be configured before starting the camera.",
                ),
            )
        }
        guard
            let device = AVCaptureDevice.default(
                .builtInWideAngleCamera,
                for: .video,
                position: .unspecified,
            )
        else {
            throw CameraConfigurationError(
                reason: .builtInCameraNotFound,
            )
        }

        let input: AVCaptureDeviceInput
        do {
            input = try AVCaptureDeviceInput(device: device)
        } catch {
            let nsError = error as NSError
            throw CameraConfigurationError(
                reason: .configurationFailed(
                    detail: "The built-in camera input could not be created "
                        + "(\(nsError.domain) \(nsError.code)).",
                ),
            )
        }

        let videoOutput = AVCaptureVideoDataOutput()
        videoOutput.alwaysDiscardsLateVideoFrames = true

        let videoDelegate = CameraVideoFrameDelegate(
            intervalMilliseconds: analysisIntervalMilliseconds,
            continuation: frameContinuation,
        )
        videoOutput.setSampleBufferDelegate(
            videoDelegate,
            queue: videoDelegateQueue,
        )

        let photoOutput = AVCapturePhotoOutput()

        captureSession.beginConfiguration()
        defer {
            captureSession.commitConfiguration()
        }

        guard captureSession.canAddInput(input) else {
            throw CameraConfigurationError(
                reason: .configurationFailed(
                    detail: "The built-in camera input could not be added to the capture session.",
                ),
            )
        }

        captureSession.addInput(input)

        guard captureSession.canAddOutput(videoOutput) else {
            captureSession.removeInput(input)
            videoOutput.setSampleBufferDelegate(nil, queue: nil)
            videoDelegate.invalidate()
            throw CameraConfigurationError(
                reason: .configurationFailed(
                    detail: "The camera analysis output could not be added to the capture session.",
                ),
            )
        }
        captureSession.addOutput(videoOutput)

        guard captureSession.canAddOutput(photoOutput) else {
            captureSession.removeOutput(videoOutput)
            captureSession.removeInput(input)
            videoOutput.setSampleBufferDelegate(nil, queue: nil)
            videoDelegate.invalidate()
            throw CameraConfigurationError(
                reason: .configurationFailed(
                    detail: "The photo output could not be added to the capture session.",
                ),
            )
        }
        captureSession.addOutput(photoOutput)

        activeVideoInput = input
        activeVideoOutput = videoOutput
        activePhotoOutput = photoOutput
        activeVideoDelegate = videoDelegate
        return device.localizedName
    }

    private func startConfiguredSession(operationGeneration: UInt64) {
        guard lifecycle.isCurrentRunningOperation(operationGeneration) else {
            return
        }

        if !captureSession.isRunning {
            captureSession.startRunning()
        }

        let previousState = lifecycle.state
        if captureSession.isRunning {
            _ = lifecycle.markRunning(
                operationGeneration: operationGeneration,
            )
        } else {
            _ = lifecycle.markUnavailable(
                .configurationFailed(
                    detail: "The capture session did not start.",
                ),
                operationGeneration: operationGeneration,
            )
        }
        publishStateIfChanged(from: previousState)
    }

    private func resetCapturePipeline() {
        cancelPendingPhotoCapture(
            detail: "The photo capture was cancelled because the camera stopped.",
        )
        activeVideoDelegate?.invalidate()
        activeVideoOutput?.setSampleBufferDelegate(nil, queue: nil)

        if captureSession.isRunning {
            captureSession.stopRunning()
        }

        guard
            activeVideoInput != nil
            || activeVideoOutput != nil
            || activePhotoOutput != nil
        else {
            return
        }

        captureSession.beginConfiguration()
        if let activePhotoOutput {
            captureSession.removeOutput(activePhotoOutput)
        }
        if let activeVideoOutput {
            captureSession.removeOutput(activeVideoOutput)
        }
        if let activeVideoInput {
            captureSession.removeInput(activeVideoInput)
        }
        captureSession.commitConfiguration()
        activeVideoInput = nil
        activeVideoOutput = nil
        activePhotoOutput = nil
        activeVideoDelegate = nil
    }

    private func makePhotoSettings(
        for output: AVCapturePhotoOutput,
    ) throws -> (AVCapturePhotoSettings, OriginalImageFileType) {
        if output.availablePhotoCodecTypes.contains(.hevc) {
            return (
                AVCapturePhotoSettings(
                    format: [AVVideoCodecKey: AVVideoCodecType.hevc],
                ),
                .heic,
            )
        }

        guard output.availablePhotoCodecTypes.contains(.jpeg) else {
            throw CameraCaptureError.captureFailed(
                detail: "The camera does not support HEVC or JPEG photo capture.",
            )
        }

        return (
            AVCapturePhotoSettings(
                format: [AVVideoCodecKey: AVVideoCodecType.jpeg],
            ),
            .jpeg,
        )
    }

    private func completePhotoCapture(
        requestID: Int64,
        result: Result<CameraCapturedPhoto, CameraCaptureError>,
    ) {
        guard
            pendingPhotoCapture?.requestID == requestID,
            photoCaptureTracker.complete(requestID: requestID),
            let pendingPhotoCapture
        else {
            return
        }

        self.pendingPhotoCapture = nil
        switch result {
        case let .success(photo):
            pendingPhotoCapture.continuation.resume(returning: photo)
        case let .failure(error):
            pendingPhotoCapture.continuation.resume(throwing: error)
        }
    }

    private func cancelPendingPhotoCapture(detail: String) {
        guard
            let requestID = photoCaptureTracker.cancel(),
            let pendingPhotoCapture,
            pendingPhotoCapture.requestID == requestID
        else {
            return
        }

        pendingPhotoCapture.delegate.cancel()
        self.pendingPhotoCapture = nil
        pendingPhotoCapture.continuation.resume(
            throwing: CameraCaptureError.captureFailed(detail: detail),
        )
    }

    private func transitionToUnavailable(
        _ reason: CameraPreviewUnavailableReason,
        operationGeneration: UInt64,
    ) {
        let previousState = lifecycle.state
        _ = lifecycle.markUnavailable(
            reason,
            operationGeneration: operationGeneration,
        )
        publishStateIfChanged(from: previousState)
    }

    private func publishStateIfChanged(
        from previousState: CameraPreviewState,
    ) {
        guard lifecycle.state != previousState else {
            return
        }
        stateContinuation.yield(lifecycle.state)
    }
}

extension CameraService {
    private func ensureSessionObservers() {
        guard observerTokens.isEmpty else {
            return
        }

        let notificationCenter = NotificationCenter.default
        observerTokens = [
            notificationCenter.addObserver(
                forName: AVCaptureSession.didStartRunningNotification,
                object: captureSession,
                queue: nil,
            ) { [weak self] _ in
                Task {
                    await self?.handleSessionEvent(.didStart)
                }
            },
            notificationCenter.addObserver(
                forName: AVCaptureSession.didStopRunningNotification,
                object: captureSession,
                queue: nil,
            ) { [weak self] _ in
                Task {
                    await self?.handleSessionEvent(.didStop)
                }
            },
            notificationCenter.addObserver(
                forName: AVCaptureSession.wasInterruptedNotification,
                object: captureSession,
                queue: nil,
            ) { [weak self] _ in
                Task {
                    await self?.handleSessionEvent(.interrupted)
                }
            },
            notificationCenter.addObserver(
                forName: AVCaptureSession.interruptionEndedNotification,
                object: captureSession,
                queue: nil,
            ) { [weak self] _ in
                Task {
                    await self?.handleSessionEvent(.interruptionEnded)
                }
            },
            notificationCenter.addObserver(
                forName: AVCaptureSession.runtimeErrorNotification,
                object: captureSession,
                queue: nil,
            ) { [weak self] notification in
                let detail = Self.runtimeErrorDetail(notification)
                Task {
                    await self?.handleSessionEvent(
                        .runtimeError(detail: detail),
                    )
                }
            },
        ]
    }

    private func handleSessionEvent(_ event: CameraSessionEvent) {
        let previousState = lifecycle.state

        switch event {
        case .didStart:
            _ = lifecycle.sessionDidStart()
        case .didStop:
            _ = lifecycle.sessionDidStop()
        case .interrupted:
            guard lifecycle.markInterrupted() else {
                return
            }
            cancelPendingPhotoCapture(
                detail: "The photo capture was cancelled because the camera was interrupted.",
            )
        case .interruptionEnded:
            guard
                let operationGeneration =
                lifecycle
                    .beginInterruptionRecovery()
            else {
                return
            }
            publishStateIfChanged(from: previousState)
            startConfiguredSession(
                operationGeneration: operationGeneration,
            )
            return
        case let .runtimeError(detail):
            guard lifecycle.runtimeFailed(detail: detail) else {
                return
            }
            resetCapturePipeline()
        }

        publishStateIfChanged(from: previousState)
    }

    private nonisolated static func runtimeErrorDetail(
        _ notification: Notification,
    ) -> String {
        guard
            let error = notification.userInfo?[AVCaptureSessionErrorKey]
            as? NSError
        else {
            return "The capture session reported an unknown runtime error."
        }

        return "The capture session reported \(error.domain) error \(error.code)."
    }
}

private struct CameraConfigurationError: Error {
    let reason: CameraPreviewUnavailableReason
}

private struct PendingPhotoCapture {
    let requestID: Int64
    let delegate: CameraPhotoCaptureDelegate
    let continuation: CheckedContinuation<CameraCapturedPhoto, any Error>
}

private enum CameraSessionEvent {
    case didStart
    case didStop
    case interrupted
    case interruptionEnded
    case runtimeError(detail: String)
}

private extension CameraAuthorizationClient {
    static let live = CameraAuthorizationClient(
        status: {
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                .authorized
            case .notDetermined:
                .notDetermined
            case .denied:
                .denied
            case .restricted:
                .restricted
            @unknown default:
                .unknown
            }
        },
        requestAccess: {
            await AVCaptureDevice.requestAccess(for: .video)
        },
    )
}
