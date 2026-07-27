import PaperBook
import SwiftUI

struct CameraDevicePicker: View {
    let devices: [CameraDeviceDescriptor]
    let selectedDeviceID: String?
    let selectionIssueDetail: String?
    let isDisabled: Bool
    let select: (String) async -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("CAMERA")
                .font(.caption2)
                .fontWeight(.bold)
                .foregroundStyle(.secondary)
                .tracking(0.8)

            Menu {
                ForEach(devices) { device in
                    Button {
                        Task {
                            await select(device.id)
                        }
                    } label: {
                        Label(
                            deviceLabel(device),
                            systemImage: device.id == selectedDeviceID
                                ? "checkmark"
                                : device.kind.symbol,
                        )
                    }
                }
            } label: {
                HStack(spacing: 12) {
                    Image(
                        systemName:
                        selectedDevice?.kind.symbol ?? "video.fill",
                    )
                    .font(.title3)
                    .frame(width: 24)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Camera input")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(selectedDevice?.name ?? "Choose camera")
                            .font(.headline)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 12)

                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(minWidth: 280)
                .background(
                    .ultraThickMaterial,
                    in: RoundedRectangle(cornerRadius: 14),
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(.white.opacity(0.22), lineWidth: 1)
                }
                .contentShape(RoundedRectangle(cornerRadius: 14))
            }
            .disabled(isDisabled || devices.isEmpty)
            .buttonStyle(.plain)
            .accessibilityLabel("Camera input")
            .accessibilityValue(selectedDevice?.name ?? "No camera selected")
            .accessibilityHint("Choose the built-in camera or a connected iPhone.")

            if let selectionIssueDetail {
                Text(selectionIssueDetail)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var selectedDevice: CameraDeviceDescriptor? {
        devices.first { $0.id == selectedDeviceID }
    }

    private func deviceLabel(
        _ device: CameraDeviceDescriptor,
    ) -> String {
        "\(device.name) — \(device.kind.displayName)"
    }
}

struct CameraStatusBadge: View {
    let status: CameraStatusDescriptor

    var body: some View {
        HStack(spacing: 10) {
            if status.showsProgress {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: status.symbol)
                    .foregroundStyle(status.accent)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(status.title)
                    .font(.headline)
                Text(status.shortDetail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

struct CameraStatusMessage: View {
    let status: CameraStatusDescriptor

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: status.symbol)
                .font(.system(size: 42, weight: .medium))
                .foregroundStyle(status.accent)

            Text(status.title)
                .font(.title2)
                .fontWeight(.semibold)

            Text(status.detail)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
        }
        .padding(24)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

struct CameraControls: View {
    let cameraState: CameraPreviewState
    let actionsLocked: Bool
    let start: () async -> Void
    let pause: () async -> Void
    let resume: () async -> Void
    let stop: () async -> Void
    let retry: () async -> Void

    var body: some View {
        HStack(spacing: 12) {
            if cameraState.canStart {
                actionButton("Start camera", symbol: "video.fill", action: start)
                    .buttonStyle(.borderedProminent)
            }

            if cameraState.canPause {
                actionButton("Pause", symbol: "pause.fill", action: pause)
            }

            if cameraState.canResume {
                actionButton("Resume", symbol: "play.fill", action: resume)
                    .buttonStyle(.borderedProminent)
            }

            if cameraState.canRetry {
                actionButton("Retry camera", symbol: "arrow.clockwise", action: retry)
                    .buttonStyle(.borderedProminent)
            }

            if cameraState.canStop, cameraState.unavailableReason == nil {
                actionButton("Stop camera", symbol: "stop.fill", action: stop)
            }
        }
        .controlSize(.large)
        .disabled(actionsLocked)
        .padding(12)
        .background(.regularMaterial, in: Capsule())
        .accessibilityHint(
            actionsLocked
                ? "Camera controls are unavailable while a photo is captured or saved."
                : "",
        )
    }

    private func actionButton(
        _ title: String,
        symbol: String,
        action: @escaping () async -> Void,
    ) -> some View {
        Button {
            Task {
                await action()
            }
        } label: {
            Label(title, systemImage: symbol)
        }
    }
}

private extension CameraDeviceKind {
    var displayName: String {
        switch self {
        case .builtIn:
            "Built-in"
        case .continuity:
            "iPhone"
        }
    }

    var symbol: String {
        switch self {
        case .builtIn:
            "laptopcomputer"
        case .continuity:
            "iphone"
        }
    }
}

struct CameraStatusDescriptor {
    let title: String
    let shortDetail: String
    let detail: String
    let symbol: String
    let accent: Color
    let showsProgress: Bool
    let isLive: Bool

    init(
        cameraState: CameraPreviewState,
        videoSignalState: CameraVideoSignalState,
    ) {
        switch cameraState {
        case .stopped:
            self = .stopped
        case .waitingForPermission:
            self = .waitingForPermission
        case .starting:
            self = .starting
        case let .running(deviceName):
            self = .running(
                deviceName: deviceName,
                videoSignalState: videoSignalState,
            )
        case let .paused(deviceName):
            self = .paused(deviceName: deviceName)
        case let .interrupted(deviceName):
            self = .interrupted(deviceName: deviceName)
        case let .unavailable(reason):
            self = .unavailable(reason: reason)
        }
    }

    private static let stopped = CameraStatusDescriptor(
        title: "Camera stopped",
        shortDetail: "The selected camera is off",
        detail: "Start the selected camera to show its live image here.",
        symbol: "video.slash.fill",
        accent: .secondary,
    )

    private static let waitingForPermission = CameraStatusDescriptor(
        title: "Waiting for camera permission",
        shortDetail: "Respond to the macOS permission prompt",
        detail: "PaperBook will start the selected camera after access is granted.",
        symbol: "hand.raised.fill",
        accent: .orange,
        showsProgress: true,
    )

    private static let starting = CameraStatusDescriptor(
        title: "Starting camera",
        shortDetail: "Opening the selected camera",
        detail: "The camera is not live yet. PaperBook is waiting for the capture session to start.",
        symbol: "video.fill",
        accent: .blue,
        showsProgress: true,
    )

    private static func running(
        deviceName: String,
        videoSignalState: CameraVideoSignalState,
    ) -> CameraStatusDescriptor {
        switch videoSignalState {
        case .inactive, .waitingForFrames:
            CameraStatusDescriptor(
                title: "Camera connected",
                shortDetail: "Waiting for video from \(deviceName)",
                detail: "PaperBook opened \(deviceName) and is waiting for its first visible frame.",
                symbol: "video.fill",
                accent: .blue,
                showsProgress: true,
            )
        case .blankFrames:
            CameraStatusDescriptor(
                title: "Waiting for a visible camera image",
                shortDetail: "\(deviceName) is returning blank video",
                detail: "Keep the iPhone unlocked and available to Continuity Camera. "
                    + "A USB connection can make the video link more reliable.",
                symbol: "video.slash.fill",
                accent: .orange,
                showsProgress: true,
            )
        case .receivingFrames:
            CameraStatusDescriptor(
                title: "Camera live",
                shortDetail: deviceName,
                detail: "Live image from \(deviceName).",
                symbol: "circle.fill",
                accent: .green,
                isLive: true,
            )
        }
    }

    private static func paused(deviceName: String) -> CameraStatusDescriptor {
        CameraStatusDescriptor(
            title: "Camera paused",
            shortDetail: deviceName,
            detail: "The capture session is paused. Resume it to continue the live preview.",
            symbol: "pause.circle.fill",
            accent: .yellow,
        )
    }

    private static func interrupted(deviceName: String?) -> CameraStatusDescriptor {
        CameraStatusDescriptor(
            title: "Camera interrupted",
            shortDetail: deviceName ?? "The capture session was interrupted",
            detail: "macOS interrupted the camera. Retry when the camera becomes available.",
            symbol: "exclamationmark.video.fill",
            accent: .orange,
        )
    }

    private static func unavailable(
        reason: CameraPreviewUnavailableReason,
    ) -> CameraStatusDescriptor {
        switch reason {
        case .permissionDenied:
            permissionDenied
        case .permissionRestricted:
            permissionRestricted
        case .cameraNotFound:
            cameraNotFound
        case let .configurationFailed(detail):
            configurationFailed(detail: detail)
        case let .runtimeError(detail):
            runtimeError(detail: detail)
        }
    }

    private static let permissionDenied = CameraStatusDescriptor(
        title: "Camera access denied",
        shortDetail: "Camera access is off",
        detail: "Allow PaperBook in System Settings › Privacy & Security › Camera, then retry.",
        symbol: "hand.raised.slash.fill",
        accent: .red,
    )

    private static let permissionRestricted = CameraStatusDescriptor(
        title: "Camera access restricted",
        shortDetail: "The selected camera cannot start",
        detail: "Camera access is restricted by this Mac's system policy.",
        symbol: "lock.fill",
        accent: .red,
    )

    private static let cameraNotFound = CameraStatusDescriptor(
        title: "Camera not found",
        shortDetail: "No available camera is connected",
        detail: "Connect a camera or make an iPhone available to Continuity Camera, then retry.",
        symbol: "video.slash.fill",
        accent: .red,
    )

    private static func configurationFailed(detail: String) -> CameraStatusDescriptor {
        CameraStatusDescriptor(
            title: "Camera setup failed",
            shortDetail: "The capture session is not running",
            detail: detail,
            symbol: "exclamationmark.video.fill",
            accent: .red,
        )
    }

    private static func runtimeError(detail: String) -> CameraStatusDescriptor {
        CameraStatusDescriptor(
            title: "Camera stopped unexpectedly",
            shortDetail: "The capture session is not running",
            detail: detail,
            symbol: "exclamationmark.video.fill",
            accent: .red,
        )
    }

    private init(
        title: String,
        shortDetail: String,
        detail: String,
        symbol: String,
        accent: Color,
        showsProgress: Bool = false,
        isLive: Bool = false,
    ) {
        self.title = title
        self.shortDetail = shortDetail
        self.detail = detail
        self.symbol = symbol
        self.accent = accent
        self.showsProgress = showsProgress
        self.isLive = isLive
    }
}
