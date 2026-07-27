@testable import PaperBook
import Testing

struct CameraFrameAdmissionGateTests {
    @Test func `closed gate does not issue a ticket`() {
        let gate = CameraFrameAdmissionGate()

        #expect(gate.issueTicket() == nil)
    }

    @Test func `open gate accepts its current ticket`() throws {
        var gate = CameraFrameAdmissionGate()
        gate.open()

        let ticket = try #require(gate.issueTicket())

        #expect(gate.accepts(ticket))
    }

    @Test func `closing the gate invalidates an in flight ticket`() throws {
        var gate = CameraFrameAdmissionGate()
        gate.open()
        let ticket = try #require(gate.issueTicket())

        gate.close()

        #expect(!gate.accepts(ticket))
        #expect(gate.issueTicket() == nil)
    }

    @Test func `reopening the gate does not revive an old ticket`() throws {
        var gate = CameraFrameAdmissionGate()
        gate.open()
        let oldTicket = try #require(gate.issueTicket())

        gate.close()
        gate.open()
        let newTicket = try #require(gate.issueTicket())

        #expect(!gate.accepts(oldTicket))
        #expect(gate.accepts(newTicket))
    }

    @Test func `reopening rejects frames captured before the operation ended`() throws {
        var gate = CameraFrameAdmissionGate()
        gate.open(notBeforeTimestampMilliseconds: 200)

        #expect(gate.issueTicket(frameTimestampMilliseconds: 199) == nil)
        let ticket = try #require(
            gate.issueTicket(frameTimestampMilliseconds: 200),
        )
        #expect(gate.accepts(ticket))
    }
}
