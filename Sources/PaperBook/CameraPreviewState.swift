public enum CameraPreviewUnavailableReason: Equatable, Sendable {
    case permissionDenied
    case permissionRestricted
    case cameraNotFound
    case configurationFailed(detail: String)
    case runtimeError(detail: String)
}

public enum CameraDeviceKind: String, Codable, Equatable, Sendable {
    case builtIn
    case continuity
}

public enum CameraVideoSignalState: Equatable, Sendable {
    case inactive
    case waitingForFrames
    case blankFrames
    case receivingFrames
}

public struct CameraDeviceDescriptor: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let kind: CameraDeviceKind

    public init(
        id: String,
        name: String,
        kind: CameraDeviceKind,
    ) {
        self.id = id
        self.name = name
        self.kind = kind
    }
}

public struct CameraDeviceSnapshot: Equatable, Sendable {
    public let devices: [CameraDeviceDescriptor]
    public let selectedDeviceID: String?

    public init(
        devices: [CameraDeviceDescriptor],
        selectedDeviceID: String?,
    ) {
        self.devices = devices
        self.selectedDeviceID = selectedDeviceID
    }

    public var selectedDevice: CameraDeviceDescriptor? {
        devices.first { $0.id == selectedDeviceID }
    }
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

    public var canSelectDevice: Bool {
        switch self {
        case .stopped, .running, .paused, .unavailable:
            true
        case .waitingForPermission, .starting, .interrupted:
            false
        }
    }
}
