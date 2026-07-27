public enum LiveCaptureWorkflowState: Equatable, Sendable {
    case searching
    case adjusting
    case stabilizing
    case captureRequested
    case captureFailed(detail: String)
    case savingOriginal
    case waitingForChange
    case storagePaused
    case paused
    case stopped
}

public enum LiveCaptureEvent: Equatable, Sendable {
    case start
    case analysis(LiveCaptureAnalysisSample)
    case captureCandidateRejected(generation: UInt64)
    case photoCaptured(generation: UInt64)
    case photoCaptureFailed(generation: UInt64, detail: String)
    case durableCommitSucceeded(generation: UInt64)
    case durableCommitFailed(generation: UInt64, detail: String)
    case pageChangeConfirmed(generation: UInt64)
    case captureRetryRequested
    case storageRecovered
    case pause
    case resume
    case stop
}

public enum LiveCaptureCommand: Equatable, Sendable {
    case captureOriginal(generation: UInt64)
}

public struct LiveCaptureStateMachine: Equatable, Sendable {
    public let parameters: LiveCaptureProcessingParameters
    public private(set) var state: LiveCaptureWorkflowState
    public private(set) var currentGeneration: UInt64
    public private(set) var latestAnalysisResult: LiveCaptureAnalysisResult?
    public private(set) var qualifyingSampleCount: Int
    public private(set) var storageFailureDetail: String?

    private var qualifyingSinceMilliseconds: UInt64?
    private var latestSampleTimeMilliseconds: UInt64?
    private var resumeTarget: ResumeTarget?

    public init(parameters: LiveCaptureProcessingParameters) {
        self.parameters = parameters
        state = .stopped
        currentGeneration = 0
        latestAnalysisResult = nil
        qualifyingSampleCount = 0
        storageFailureDetail = nil
        qualifyingSinceMilliseconds = nil
        latestSampleTimeMilliseconds = nil
        resumeTarget = nil
    }

    @discardableResult
    // swiftlint:disable:next cyclomatic_complexity
    public mutating func handle(
        _ event: LiveCaptureEvent,
    ) -> LiveCaptureCommand? {
        switch event {
        case .start:
            guard state == .stopped else {
                return nil
            }
            beginGeneration(in: .searching)
        case let .analysis(sample):
            return handleAnalysis(sample)
        case let .captureCandidateRejected(eventGeneration):
            guard accepts(eventGeneration, in: .captureRequested) else {
                return nil
            }
            state = .waitingForChange
            latestAnalysisResult = nil
            resetQualification()
        case let .photoCaptured(eventGeneration):
            guard accepts(eventGeneration, in: .captureRequested) else {
                return nil
            }
            state = .savingOriginal
        case let .photoCaptureFailed(eventGeneration, detail):
            guard accepts(eventGeneration, in: .captureRequested) else {
                return nil
            }
            state = .captureFailed(detail: detail)
            latestAnalysisResult = nil
            resetQualification()
        case let .durableCommitSucceeded(eventGeneration):
            guard accepts(eventGeneration, in: .savingOriginal) else {
                return nil
            }
            state = .waitingForChange
            resetQualification()
        case let .durableCommitFailed(eventGeneration, detail):
            guard accepts(eventGeneration, in: .savingOriginal) else {
                return nil
            }
            state = .storagePaused
            storageFailureDetail = detail
            resetQualification()
        case let .pageChangeConfirmed(eventGeneration):
            guard accepts(eventGeneration, in: .waitingForChange) else {
                return nil
            }
            beginGeneration(in: .searching)
        case .captureRetryRequested:
            guard case .captureFailed = state else {
                return nil
            }
            beginGeneration(in: .searching)
        case .storageRecovered:
            guard state == .storagePaused else {
                return nil
            }
            beginGeneration(in: .searching)
        case .pause:
            pauseIfPossible()
        case .resume:
            resumeIfPossible()
        case .stop:
            stop()
        }
        return nil
    }

    private mutating func handleAnalysis(
        _ sample: LiveCaptureAnalysisSample,
    ) -> LiveCaptureCommand? {
        guard
            sample.generation == currentGeneration,
            state == .searching || state == .adjusting || state == .stabilizing
        else {
            return nil
        }
        if let latestSampleTimeMilliseconds,
           sample.observedAtMilliseconds <= latestSampleTimeMilliseconds
        {
            return nil
        }

        latestSampleTimeMilliseconds = sample.observedAtMilliseconds
        latestAnalysisResult = sample.result

        switch sample.result {
        case .noDocument:
            state = .searching
            resetQualification()
        case .adjusting:
            state = .adjusting
            resetQualification()
        case .ready:
            return handleReadySample(at: sample.observedAtMilliseconds)
        }
        return nil
    }

    private mutating func handleReadySample(
        at observedAtMilliseconds: UInt64,
    ) -> LiveCaptureCommand? {
        if qualifyingSampleCount == 0 {
            qualifyingSinceMilliseconds = observedAtMilliseconds
        }
        qualifyingSampleCount += 1

        let reachedSampleCount = qualifyingSampleCount
            >= parameters.minimumConsecutiveQualifyingSamples
        let stableDuration = observedAtMilliseconds
            - (qualifyingSinceMilliseconds ?? observedAtMilliseconds)
        let reachedStableDuration = stableDuration
            >= parameters.minimumStableDurationMilliseconds

        guard reachedSampleCount, reachedStableDuration else {
            state = .stabilizing
            return nil
        }

        state = .captureRequested
        return .captureOriginal(generation: currentGeneration)
    }

    private mutating func pauseIfPossible() {
        switch state {
        case .searching, .adjusting, .stabilizing:
            resumeTarget = .searching
        case .waitingForChange:
            resumeTarget = .waitingForChange
        case .captureRequested, .captureFailed, .savingOriginal, .storagePaused,
             .paused, .stopped:
            return
        }

        invalidateGeneration()
        state = .paused
        latestAnalysisResult = nil
        resetQualification()
    }

    private mutating func resumeIfPossible() {
        guard state == .paused, let resumeTarget else {
            return
        }

        switch resumeTarget {
        case .searching:
            beginGeneration(in: .searching)
        case .waitingForChange:
            beginGeneration(in: .waitingForChange)
        }
    }

    private mutating func stop() {
        guard state != .stopped else {
            return
        }
        invalidateGeneration()
        state = .stopped
        latestAnalysisResult = nil
        storageFailureDetail = nil
        resumeTarget = nil
        resetQualification()
    }

    private mutating func beginGeneration(
        in initialState: LiveCaptureWorkflowState,
    ) {
        invalidateGeneration()
        state = initialState
        latestAnalysisResult = nil
        storageFailureDetail = nil
        resumeTarget = nil
        resetQualification()
        latestSampleTimeMilliseconds = nil
    }

    private mutating func invalidateGeneration() {
        currentGeneration &+= 1
    }

    private mutating func resetQualification() {
        qualifyingSampleCount = 0
        qualifyingSinceMilliseconds = nil
    }

    private func accepts(
        _ eventGeneration: UInt64,
        in expectedState: LiveCaptureWorkflowState,
    ) -> Bool {
        eventGeneration == currentGeneration && state == expectedState
    }
}

private enum ResumeTarget: Equatable {
    case searching
    case waitingForChange
}
