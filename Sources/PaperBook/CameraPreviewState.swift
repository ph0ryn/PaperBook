public enum CameraPreviewUnavailableReason: Equatable, Sendable {
    case permissionDenied
    case permissionRestricted
    case builtInCameraNotFound
    case configurationFailed(detail: String)
    case runtimeError(detail: String)
}

public enum CameraPreviewState: Equatable, Sendable {
    case stopped
    case waitingForPermission
    case starting
    case running(deviceName: String)
    case paused(deviceName: String)
    case interrupted(deviceName: String?)
    case unavailable(CameraPreviewUnavailableReason)

    public var deviceName: String? {
        switch self {
        case let .running(deviceName), let .paused(deviceName):
            deviceName
        case let .interrupted(deviceName):
            deviceName
        case .stopped, .waitingForPermission, .starting, .unavailable:
            nil
        }
    }

    public var unavailableReason: CameraPreviewUnavailableReason? {
        guard case let .unavailable(reason) = self else {
            return nil
        }
        return reason
    }

    public var canStart: Bool {
        self == .stopped
    }

    public var canPause: Bool {
        guard case .running = self else {
            return false
        }
        return true
    }

    public var canResume: Bool {
        guard case .paused = self else {
            return false
        }
        return true
    }

    public var canStop: Bool {
        self != .stopped
    }

    public var canRetry: Bool {
        switch self {
        case .interrupted, .unavailable:
            true
        case .stopped, .waitingForPermission, .starting, .running, .paused:
            false
        }
    }
}
