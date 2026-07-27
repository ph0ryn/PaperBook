import PaperBook

enum CameraStartPhase: Equatable {
    case waitingForPermission
    case starting
    case unavailable(CameraPreviewUnavailableReason)
}

struct CameraLifecycle {
    enum Intent: Equatable {
        case stopped
        case running
        case paused
    }

    private(set) var state = CameraPreviewState.stopped
    private(set) var generation: UInt64 = 0
    private(set) var intent = Intent.stopped
    private(set) var deviceName: String?

    func canBeginStart(isRetry: Bool) -> Bool {
        if isRetry {
            switch state {
            case .interrupted, .unavailable:
                true
            case .stopped, .waitingForPermission, .starting, .running, .paused:
                false
            }
        } else {
            state == .stopped
        }
    }

    mutating func beginStart(
        phase: CameraStartPhase,
        isRetry: Bool,
    ) -> UInt64? {
        guard canBeginStart(isRetry: isRetry) else {
            return nil
        }

        advanceGeneration()
        deviceName = nil

        switch phase {
        case .waitingForPermission:
            intent = .running
            state = .waitingForPermission
        case .starting:
            intent = .running
            state = .starting
        case let .unavailable(reason):
            intent = .stopped
            state = .unavailable(reason)
        }

        return generation
    }

    func isCurrentRunningOperation(_ operationGeneration: UInt64) -> Bool {
        generation == operationGeneration && intent == .running
    }

    mutating func proceedToStarting(
        operationGeneration: UInt64,
    ) -> Bool {
        guard
            isCurrentRunningOperation(operationGeneration),
            state == .waitingForPermission
        else {
            return false
        }

        state = .starting
        return true
    }

    mutating func recordConfiguredDevice(
        name: String,
        operationGeneration: UInt64,
    ) -> Bool {
        guard
            isCurrentRunningOperation(operationGeneration),
            state == .starting
        else {
            return false
        }

        deviceName = name
        return true
    }

    mutating func markRunning(
        operationGeneration: UInt64,
    ) -> Bool {
        guard
            isCurrentRunningOperation(operationGeneration),
            state == .starting,
            let deviceName
        else {
            return false
        }

        state = .running(deviceName: deviceName)
        return true
    }

    mutating func replaceConfiguredDevice(name: String) -> Bool {
        switch state {
        case .running, .paused, .interrupted:
            break
        case .stopped, .waitingForPermission, .starting, .unavailable:
            return false
        }
        advanceGeneration()

        switch state {
        case .running:
            deviceName = name
            state = .running(deviceName: name)
        case .paused:
            deviceName = name
            state = .paused(deviceName: name)
        case .interrupted:
            deviceName = name
            state = .interrupted(deviceName: name)
        case .stopped, .waitingForPermission, .starting, .unavailable:
            preconditionFailure("Unsupported camera state.")
        }
        return true
    }

    mutating func markUnavailable(
        _ reason: CameraPreviewUnavailableReason,
        operationGeneration: UInt64,
    ) -> Bool {
        guard generation == operationGeneration else {
            return false
        }

        intent = .stopped
        deviceName = nil
        state = .unavailable(reason)
        return true
    }

    mutating func beginPause() -> UInt64? {
        guard case let .running(deviceName) = state else {
            return nil
        }

        advanceGeneration()
        intent = .paused
        self.deviceName = deviceName
        return generation
    }

    mutating func completePause(
        operationGeneration: UInt64,
    ) -> Bool {
        guard
            generation == operationGeneration,
            intent == .paused,
            let deviceName
        else {
            return false
        }

        state = .paused(deviceName: deviceName)
        return true
    }

    mutating func beginResume() -> UInt64? {
        guard case let .paused(deviceName) = state else {
            return nil
        }

        advanceGeneration()
        intent = .running
        self.deviceName = deviceName
        state = .starting
        return generation
    }

    mutating func beginStop() -> UInt64 {
        advanceGeneration()
        intent = .stopped
        return generation
    }

    mutating func completeStop(
        operationGeneration: UInt64,
    ) -> Bool {
        guard
            generation == operationGeneration,
            intent == .stopped
        else {
            return false
        }

        deviceName = nil
        state = .stopped
        return true
    }

    mutating func markInterrupted() -> Bool {
        guard intent == .running else {
            return false
        }

        switch state {
        case .starting, .running:
            advanceGeneration()
            state = .interrupted(deviceName: deviceName)
            return true
        case .stopped, .waitingForPermission, .paused, .interrupted, .unavailable:
            return false
        }
    }

    mutating func beginInterruptionRecovery() -> UInt64? {
        guard
            intent == .running,
            case .interrupted = state
        else {
            return nil
        }

        advanceGeneration()
        state = .starting
        return generation
    }

    mutating func sessionDidStart() -> Bool {
        guard
            intent == .running,
            state == .starting,
            let deviceName
        else {
            return false
        }

        state = .running(deviceName: deviceName)
        return true
    }

    mutating func sessionDidStop() -> Bool {
        switch intent {
        case .paused:
            guard let deviceName else {
                return false
            }
            state = .paused(deviceName: deviceName)
            return true
        case .stopped:
            guard !state.isUnavailable else {
                return false
            }
            deviceName = nil
            state = .stopped
            return true
        case .running:
            return false
        }
    }

    mutating func runtimeFailed(detail: String) -> Bool {
        guard state != .stopped else {
            return false
        }

        advanceGeneration()
        intent = .stopped
        deviceName = nil
        state = .unavailable(.runtimeError(detail: detail))
        return true
    }

    private mutating func advanceGeneration() {
        generation &+= 1
    }
}

private extension CameraPreviewState {
    var isUnavailable: Bool {
        if case .unavailable = self {
            return true
        }
        return false
    }
}
