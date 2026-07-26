@testable import PaperBookCamera
import Testing

struct CameraPhotoCaptureTrackerTests {
    @Test func `only one capture is active and stale completion is ignored`() {
        var tracker = CameraPhotoCaptureTracker()

        let didBeginFirst = tracker.begin(requestID: 10)
        let didBeginDuplicate = tracker.begin(requestID: 11)
        let cancelledRequestID = tracker.cancel()
        let didCompleteCancelled = tracker.complete(requestID: 10)
        let didBeginSecond = tracker.begin(requestID: 11)
        let didCompleteStale = tracker.complete(requestID: 10)
        let didCompleteSecond = tracker.complete(requestID: 11)

        #expect(didBeginFirst)
        #expect(!didBeginDuplicate)
        #expect(cancelledRequestID == 10)
        #expect(!didCompleteCancelled)
        #expect(didBeginSecond)
        #expect(!didCompleteStale)
        #expect(didCompleteSecond)
        #expect(tracker.requestID == nil)
    }
}
