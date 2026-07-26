@testable import PaperBookCamera
import Testing

struct CameraFrameIntervalGateTests {
    @Test func `frame gate emits at the injected interval`() {
        var gate = CameraFrameIntervalGate(
            intervalMilliseconds: 100,
        )

        let firstSequence = gate.takeSequence(at: 1000)
        let earlySequence = gate.takeSequence(at: 1099)
        let secondSequence = gate.takeSequence(at: 1100)
        let nextEarlySequence = gate.takeSequence(at: 1150)
        let thirdSequence = gate.takeSequence(at: 1200)

        #expect(firstSequence == 0)
        #expect(earlySequence == nil)
        #expect(secondSequence == 1)
        #expect(nextEarlySequence == nil)
        #expect(thirdSequence == 2)
    }

    @Test func `frame gate rejects a timestamp that moves backwards`() {
        var gate = CameraFrameIntervalGate(
            intervalMilliseconds: 100,
        )

        let firstSequence = gate.takeSequence(at: 1000)
        let backwardsSequence = gate.takeSequence(at: 900)
        let recoveredSequence = gate.takeSequence(at: 1100)

        #expect(firstSequence == 0)
        #expect(backwardsSequence == nil)
        #expect(recoveredSequence == 1)
    }
}
