import PaperBook

enum CameraAuthorizationStatus: Equatable {
    case authorized
    case notDetermined
    case denied
    case restricted
    case unknown
}

enum CameraAuthorizationDecision: Equatable {
    case proceed
    case request
    case unavailable(CameraPreviewUnavailableReason)

    static func evaluate(
        _ status: CameraAuthorizationStatus,
    ) -> CameraAuthorizationDecision {
        switch status {
        case .authorized:
            .proceed
        case .notDetermined:
            .request
        case .denied:
            .unavailable(.permissionDenied)
        case .restricted:
            .unavailable(.permissionRestricted)
        case .unknown:
            .unavailable(
                .configurationFailed(
                    detail: "The camera authorization status is unsupported.",
                ),
            )
        }
    }

    static func unavailableReasonAfterDeniedRequest(
        status: CameraAuthorizationStatus,
    ) -> CameraPreviewUnavailableReason {
        if status == .restricted {
            return .permissionRestricted
        }
        return .permissionDenied
    }
}

struct CameraAuthorizationClient {
    let status: @Sendable () -> CameraAuthorizationStatus
    let requestAccess: @Sendable () async -> Bool
}
