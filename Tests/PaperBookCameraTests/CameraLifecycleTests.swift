import PaperBook
@testable import PaperBookCamera
import Testing

struct CameraLifecycleTests {
    @Test func `camera replacement advances generation and updates the active name`() throws {
        var lifecycle = try runningLifecycle()
        let previousGeneration = lifecycle.generation

        let didReplaceDevice = lifecycle.replaceConfiguredDevice(
            name: "iPhone Camera",
        )

        #expect(didReplaceDevice)
        #expect(lifecycle.generation == previousGeneration + 1)
        #expect(
            lifecycle.state
                == .running(deviceName: "iPhone Camera"),
        )
    }

    @Test func `camera lifecycle follows start pause resume and stop`() throws {
        var lifecycle = CameraLifecycle()

        let startResult = lifecycle.beginStart(
            phase: .waitingForPermission,
            isRetry: false,
        )
        let startGeneration = try #require(startResult)
        #expect(lifecycle.state == .waitingForPermission)
        let didProceedToStarting = lifecycle.proceedToStarting(
            operationGeneration: startGeneration,
        )
        #expect(didProceedToStarting)
        #expect(lifecycle.state == .starting)
        let didRecordDevice = lifecycle.recordConfiguredDevice(
            name: "Built-in Camera",
            operationGeneration: startGeneration,
        )
        #expect(didRecordDevice)
        let didMarkRunning = lifecycle.markRunning(
            operationGeneration: startGeneration,
        )
        #expect(didMarkRunning)
        #expect(
            lifecycle.state
                == .running(deviceName: "Built-in Camera"),
        )

        let pauseResult = lifecycle.beginPause()
        let pauseGeneration = try #require(pauseResult)
        let didCompletePause = lifecycle.completePause(
            operationGeneration: pauseGeneration,
        )
        #expect(didCompletePause)
        #expect(
            lifecycle.state
                == .paused(deviceName: "Built-in Camera"),
        )

        let resumeResult = lifecycle.beginResume()
        let resumeGeneration = try #require(resumeResult)
        #expect(lifecycle.state == .starting)
        let didResumeRunning = lifecycle.markRunning(
            operationGeneration: resumeGeneration,
        )
        #expect(didResumeRunning)
        #expect(
            lifecycle.state
                == .running(deviceName: "Built-in Camera"),
        )

        let stopGeneration = lifecycle.beginStop()
        let didCompleteStop = lifecycle.completeStop(
            operationGeneration: stopGeneration,
        )
        #expect(didCompleteStop)
        #expect(lifecycle.state == .stopped)
    }

    @Test func `stop invalidates a pending authorization result`() throws {
        var lifecycle = CameraLifecycle()
        let authorizationResult = lifecycle.beginStart(
            phase: .waitingForPermission,
            isRetry: false,
        )
        let authorizationGeneration = try #require(authorizationResult)

        let stopGeneration = lifecycle.beginStop()
        let didCompleteStop = lifecycle.completeStop(
            operationGeneration: stopGeneration,
        )
        #expect(didCompleteStop)
        #expect(
            !lifecycle.isCurrentRunningOperation(
                authorizationGeneration,
            ),
        )
        let didProceedToStarting = lifecycle.proceedToStarting(
            operationGeneration: authorizationGeneration,
        )
        #expect(!didProceedToStarting)
        #expect(lifecycle.state == .stopped)
    }

    @Test func `interruption recovery only resumes the current intent`() throws {
        var lifecycle = try runningLifecycle()

        let didMarkFirstInterruption = lifecycle.markInterrupted()
        #expect(didMarkFirstInterruption)
        #expect(
            lifecycle.state
                == .interrupted(deviceName: "Built-in Camera"),
        )

        let recoveryResult = lifecycle.beginInterruptionRecovery()
        let recoveryGeneration = try #require(recoveryResult)
        #expect(lifecycle.state == .starting)
        let didRecoverRunning = lifecycle.markRunning(
            operationGeneration: recoveryGeneration,
        )
        #expect(didRecoverRunning)
        #expect(
            lifecycle.state
                == .running(deviceName: "Built-in Camera"),
        )

        let didMarkSecondInterruption = lifecycle.markInterrupted()
        #expect(didMarkSecondInterruption)
        let stopGeneration = lifecycle.beginStop()
        let didCompleteStop = lifecycle.completeStop(
            operationGeneration: stopGeneration,
        )
        #expect(didCompleteStop)
        let stoppedRecoveryResult = lifecycle.beginInterruptionRecovery()
        #expect(stoppedRecoveryResult == nil)
        #expect(lifecycle.state == .stopped)
    }

    @Test func `runtime failure is retryable and late stop does not erase it`() throws {
        var lifecycle = try runningLifecycle()

        let didFailAtRuntime = lifecycle.runtimeFailed(
            detail: "AVFoundationErrorDomain error -11819.",
        )
        #expect(didFailAtRuntime)
        #expect(
            lifecycle.state
                == .unavailable(
                    .runtimeError(
                        detail: "AVFoundationErrorDomain error -11819.",
                    ),
                ),
        )
        let didProcessLateStop = lifecycle.sessionDidStop()
        #expect(!didProcessLateStop)
        #expect(
            lifecycle.state
                == .unavailable(
                    .runtimeError(
                        detail: "AVFoundationErrorDomain error -11819.",
                    ),
                ),
        )

        let retryResult = lifecycle.beginStart(
            phase: .starting,
            isRetry: true,
        )
        let retryGeneration = try #require(retryResult)
        let didRecordDevice = lifecycle.recordConfiguredDevice(
            name: "Built-in Camera",
            operationGeneration: retryGeneration,
        )
        #expect(didRecordDevice)
        let didMarkRunning = lifecycle.markRunning(
            operationGeneration: retryGeneration,
        )
        #expect(didMarkRunning)
    }

    @Test func `start and retry are accepted only from their matching states`() throws {
        var lifecycle = CameraLifecycle()

        let initialRetryResult = lifecycle.beginStart(
            phase: .starting,
            isRetry: true,
        )
        #expect(initialRetryResult == nil)

        let startResult = lifecycle.beginStart(
            phase: .unavailable(.permissionDenied),
            isRetry: false,
        )
        let startGeneration = try #require(startResult)
        #expect(startGeneration == lifecycle.generation)
        let duplicateStartResult = lifecycle.beginStart(
            phase: .starting,
            isRetry: false,
        )
        #expect(duplicateStartResult == nil)
        let retryResult = lifecycle.beginStart(
            phase: .starting,
            isRetry: true,
        )
        #expect(retryResult != nil)
    }

    private func runningLifecycle() throws -> CameraLifecycle {
        var lifecycle = CameraLifecycle()
        let startResult = lifecycle.beginStart(
            phase: .starting,
            isRetry: false,
        )
        let generation = try #require(startResult)
        let didRecordDevice = lifecycle.recordConfiguredDevice(
            name: "Built-in Camera",
            operationGeneration: generation,
        )
        #expect(didRecordDevice)
        let didMarkRunning = lifecycle.markRunning(
            operationGeneration: generation,
        )
        #expect(didMarkRunning)
        return lifecycle
    }
}
