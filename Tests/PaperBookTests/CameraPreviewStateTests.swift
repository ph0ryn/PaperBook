@testable import PaperBook
import Testing

struct CameraPreviewStateTests {
    @Test func `camera snapshot resolves selection by stable identifier`() {
        let builtIn = CameraDeviceDescriptor(
            id: "built-in-id",
            name: "Mac Camera",
            kind: .builtIn,
        )
        let continuity = CameraDeviceDescriptor(
            id: "continuity-id",
            name: "iPhone Camera",
            kind: .continuity,
        )
        let snapshot = CameraDeviceSnapshot(
            devices: [builtIn, continuity],
            selectedDeviceID: continuity.id,
        )

        #expect(snapshot.selectedDevice == continuity)
        #expect(snapshot.devices.map(\.kind) == [.builtIn, .continuity])
    }

    @Test func `preview state exposes its device name`() {
        #expect(CameraPreviewState.stopped.deviceName == nil)
        #expect(CameraPreviewState.running(deviceName: "FaceTime HD Camera").deviceName == "FaceTime HD Camera")
        #expect(CameraPreviewState.paused(deviceName: "FaceTime HD Camera").deviceName == "FaceTime HD Camera")
        #expect(CameraPreviewState.interrupted(deviceName: "FaceTime HD Camera").deviceName == "FaceTime HD Camera")
        #expect(CameraPreviewState.interrupted(deviceName: nil).deviceName == nil)
    }

    @Test func `unavailable state preserves a stable reason and diagnostic detail`() {
        let configurationReason = CameraPreviewUnavailableReason.configurationFailed(
            detail: "The input could not be added.",
        )
        let runtimeReason = CameraPreviewUnavailableReason.runtimeError(
            detail: "The capture session stopped unexpectedly.",
        )

        #expect(CameraPreviewState.unavailable(.permissionDenied).unavailableReason == .permissionDenied)
        #expect(CameraPreviewState.unavailable(.permissionRestricted).unavailableReason == .permissionRestricted)
        #expect(
            CameraPreviewState.unavailable(.cameraNotFound).unavailableReason
                == .cameraNotFound,
        )
        #expect(CameraPreviewState.unavailable(configurationReason).unavailableReason == configurationReason)
        #expect(CameraPreviewState.unavailable(runtimeReason).unavailableReason == runtimeReason)
        #expect(CameraPreviewState.running(deviceName: "FaceTime HD Camera").unavailableReason == nil)
    }

    @Test func `only a stopped preview can start`() {
        #expect(CameraPreviewState.stopped.canStart)
        #expect(!CameraPreviewState.waitingForPermission.canStart)
        #expect(!CameraPreviewState.starting.canStart)
        #expect(!CameraPreviewState.running(deviceName: "FaceTime HD Camera").canStart)
        #expect(!CameraPreviewState.paused(deviceName: "FaceTime HD Camera").canStart)
        #expect(!CameraPreviewState.interrupted(deviceName: nil).canStart)
        #expect(!CameraPreviewState.unavailable(.permissionDenied).canStart)
    }

    @Test func `running and paused previews expose their matching controls`() {
        let running = CameraPreviewState.running(deviceName: "FaceTime HD Camera")
        let paused = CameraPreviewState.paused(deviceName: "FaceTime HD Camera")

        #expect(running.canPause)
        #expect(!running.canResume)
        #expect(!paused.canPause)
        #expect(paused.canResume)
        #expect(!CameraPreviewState.interrupted(deviceName: nil).canPause)
        #expect(!CameraPreviewState.interrupted(deviceName: nil).canResume)
    }

    @Test func `every non-stopped preview can stop`() {
        #expect(!CameraPreviewState.stopped.canStop)
        #expect(CameraPreviewState.waitingForPermission.canStop)
        #expect(CameraPreviewState.starting.canStop)
        #expect(CameraPreviewState.running(deviceName: "FaceTime HD Camera").canStop)
        #expect(CameraPreviewState.paused(deviceName: "FaceTime HD Camera").canStop)
        #expect(CameraPreviewState.interrupted(deviceName: nil).canStop)
        #expect(CameraPreviewState.unavailable(.permissionDenied).canStop)
    }

    @Test func `only interrupted and unavailable previews can retry`() {
        #expect(!CameraPreviewState.stopped.canRetry)
        #expect(!CameraPreviewState.waitingForPermission.canRetry)
        #expect(!CameraPreviewState.starting.canRetry)
        #expect(!CameraPreviewState.running(deviceName: "FaceTime HD Camera").canRetry)
        #expect(!CameraPreviewState.paused(deviceName: "FaceTime HD Camera").canRetry)
        #expect(CameraPreviewState.interrupted(deviceName: nil).canRetry)
        #expect(CameraPreviewState.unavailable(.runtimeError(detail: "Reset")).canRetry)
    }

    @Test func `device selection is unavailable during transitional states`() {
        #expect(CameraPreviewState.stopped.canSelectDevice)
        #expect(CameraPreviewState.running(deviceName: "Mac Camera").canSelectDevice)
        #expect(CameraPreviewState.paused(deviceName: "Mac Camera").canSelectDevice)
        #expect(CameraPreviewState.unavailable(.cameraNotFound).canSelectDevice)
        #expect(!CameraPreviewState.waitingForPermission.canSelectDevice)
        #expect(!CameraPreviewState.starting.canSelectDevice)
        #expect(!CameraPreviewState.interrupted(deviceName: "Mac Camera").canSelectDevice)
    }
}
