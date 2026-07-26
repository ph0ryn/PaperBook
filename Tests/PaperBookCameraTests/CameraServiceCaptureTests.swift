@testable import PaperBookCamera
import Testing

struct CameraServiceCaptureTests {
    @Test func `analysis interval must be positive`() async {
        let service = CameraService()

        do {
            try await service.configure(
                analysisIntervalMilliseconds: 0,
            )
            Issue.record("Expected a zero analysis interval to fail.")
        } catch let error as CameraAnalysisConfigurationError {
            #expect(error == .intervalMustBePositive)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func `photo capture requires a running session`() async {
        let service = CameraService()

        do {
            _ = try await service.capturePhoto()
            Issue.record("Expected capture on a stopped session to fail.")
        } catch let error as CameraCaptureError {
            #expect(error == .sessionNotRunning)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }
}
