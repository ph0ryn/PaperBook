import PaperBook
@testable import PaperBookCamera
import Testing

struct CameraAuthorizationTests {
    @Test(
        arguments: [
            (
                CameraAuthorizationStatus.authorized,
                CameraAuthorizationDecision.proceed,
            ),
            (
                CameraAuthorizationStatus.notDetermined,
                CameraAuthorizationDecision.request,
            ),
            (
                CameraAuthorizationStatus.denied,
                CameraAuthorizationDecision.unavailable(.permissionDenied),
            ),
            (
                CameraAuthorizationStatus.restricted,
                CameraAuthorizationDecision.unavailable(.permissionRestricted),
            ),
            (
                CameraAuthorizationStatus.unknown,
                CameraAuthorizationDecision.unavailable(
                    .configurationFailed(
                        detail: "The camera authorization status is unsupported.",
                    ),
                ),
            ),
        ],
    )
    func `authorization status maps to a stable decision`(
        status: CameraAuthorizationStatus,
        expectedDecision: CameraAuthorizationDecision,
    ) {
        #expect(
            CameraAuthorizationDecision.evaluate(status)
                == expectedDecision,
        )
    }

    @Test func `a denied request preserves a restricted final status`() {
        #expect(
            CameraAuthorizationDecision
                .unavailableReasonAfterDeniedRequest(status: .restricted)
                == .permissionRestricted,
        )
        #expect(
            CameraAuthorizationDecision
                .unavailableReasonAfterDeniedRequest(status: .denied)
                == .permissionDenied,
        )
        #expect(
            CameraAuthorizationDecision
                .unavailableReasonAfterDeniedRequest(status: .notDetermined)
                == .permissionDenied,
        )
    }
}
