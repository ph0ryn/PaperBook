import PaperBook
import SwiftUI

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
    let isLibraryReady: Bool
    let actionsLocked: Bool
    let start: () async -> Void
    let pause: () async -> Void
    let resume: () async -> Void
    let stop: () async -> Void
    let retry: () async -> Void

    var body: some View {
        if isLibraryReady {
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

struct CameraStatusDescriptor {
    let title: String
    let shortDetail: String
    let detail: String
    let symbol: String
    let accent: Color
    let showsProgress: Bool
    let isLive: Bool

    init(cameraState: CameraPreviewState) {
        switch cameraState {
        case .stopped:
            self = .stopped
        case .waitingForPermission:
            self = .waitingForPermission
        case .starting:
            self = .starting
        case let .running(deviceName):
            self = .running(deviceName: deviceName)
        case let .paused(deviceName):
            self = .paused(deviceName: deviceName)
        case let .interrupted(deviceName):
            self = .interrupted(deviceName: deviceName)
        case let .unavailable(reason):
            self = .unavailable(reason: reason)
        }
    }

    init(libraryState: LibraryViewModel.State) {
        switch libraryState {
        case .idle, .loading:
            self = .preparingLibrary
        case .ready:
            self = .stopped
        case .recoveryRequired:
            self = .libraryRecoveryRequired
        case .failed:
            self = .libraryFailed
        }
    }

    private static let stopped = CameraStatusDescriptor(
        title: "Camera stopped",
        shortDetail: "The built-in camera is off",
        detail: "Start the built-in camera to show its live image here.",
        symbol: "video.slash.fill",
        accent: .secondary,
    )

    private static let waitingForPermission = CameraStatusDescriptor(
        title: "Waiting for camera permission",
        shortDetail: "Respond to the macOS permission prompt",
        detail: "PaperBook will start the built-in camera after access is granted.",
        symbol: "hand.raised.fill",
        accent: .orange,
        showsProgress: true,
    )

    private static let starting = CameraStatusDescriptor(
        title: "Starting camera",
        shortDetail: "Opening the built-in camera",
        detail: "The camera is not live yet. PaperBook is waiting for the capture session to start.",
        symbol: "video.fill",
        accent: .blue,
        showsProgress: true,
    )

    private static func running(deviceName: String) -> CameraStatusDescriptor {
        CameraStatusDescriptor(
            title: "Camera live",
            shortDetail: deviceName,
            detail: "Live image from \(deviceName).",
            symbol: "circle.fill",
            accent: .green,
            isLive: true,
        )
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
        case .builtInCameraNotFound:
            builtInCameraNotFound
        case let .configurationFailed(detail):
            configurationFailed(detail: detail)
        case let .runtimeError(detail):
            runtimeError(detail: detail)
        }
    }

    private static let permissionDenied = CameraStatusDescriptor(
        title: "Camera access denied",
        shortDetail: "The built-in camera is off",
        detail: "Allow PaperBook in System Settings › Privacy & Security › Camera, then retry.",
        symbol: "hand.raised.slash.fill",
        accent: .red,
    )

    private static let permissionRestricted = CameraStatusDescriptor(
        title: "Camera access restricted",
        shortDetail: "The built-in camera cannot start",
        detail: "Camera access is restricted by this Mac's system policy.",
        symbol: "lock.fill",
        accent: .red,
    )

    private static let builtInCameraNotFound = CameraStatusDescriptor(
        title: "Built-in camera not found",
        shortDetail: "No built-in wide-angle camera is available",
        detail: "PaperBook did not switch to an iPhone or external camera.",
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

    private static let preparingLibrary = CameraStatusDescriptor(
        title: "Preparing local library",
        shortDetail: "Camera has not started",
        detail: "PaperBook checks the local library before requesting camera access.",
        symbol: "externaldrive.fill",
        accent: .blue,
        showsProgress: true,
    )

    private static let libraryRecoveryRequired = CameraStatusDescriptor(
        title: "Camera blocked",
        shortDetail: "Local library recovery is required",
        detail: "PaperBook did not request camera access because the local library needs recovery.",
        symbol: "exclamationmark.triangle.fill",
        accent: .orange,
    )

    private static let libraryFailed = CameraStatusDescriptor(
        title: "Camera blocked",
        shortDetail: "Local library could not be opened",
        detail: "Retry the local library before starting the built-in camera.",
        symbol: "xmark.octagon.fill",
        accent: .red,
    )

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
