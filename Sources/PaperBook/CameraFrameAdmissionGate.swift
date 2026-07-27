public struct CameraFrameAdmissionTicket: Equatable, Sendable {
    fileprivate let generation: UInt64
}

public struct CameraFrameAdmissionGate: Equatable, Sendable {
    public private(set) var isOpen = false

    private var generation: UInt64 = 0
    private var minimumTimestampMilliseconds: Int64 = 0

    public init() {}

    public mutating func open(
        notBeforeTimestampMilliseconds: Int64 = 0,
    ) {
        guard !isOpen else {
            return
        }

        advanceGeneration()
        minimumTimestampMilliseconds = notBeforeTimestampMilliseconds
        isOpen = true
    }

    public mutating func close() {
        guard isOpen else {
            return
        }

        advanceGeneration()
        isOpen = false
    }

    public func issueTicket(
        frameTimestampMilliseconds: Int64 = 0,
    ) -> CameraFrameAdmissionTicket? {
        guard
            isOpen,
            frameTimestampMilliseconds >= minimumTimestampMilliseconds
        else {
            return nil
        }

        return CameraFrameAdmissionTicket(generation: generation)
    }

    public func accepts(_ ticket: CameraFrameAdmissionTicket) -> Bool {
        isOpen && ticket.generation == generation
    }

    private mutating func advanceGeneration() {
        generation &+= 1
    }
}
