struct CameraFrameIntervalGate {
    let intervalMilliseconds: Int64

    private(set) var nextSequence: UInt64 = 0
    private(set) var lastEmissionTimestampMilliseconds: Int64?

    mutating func takeSequence(
        at timestampMilliseconds: Int64,
    ) -> UInt64? {
        if let lastEmissionTimestampMilliseconds {
            guard
                timestampMilliseconds >= lastEmissionTimestampMilliseconds,
                timestampMilliseconds - lastEmissionTimestampMilliseconds
                >= intervalMilliseconds
            else {
                return nil
            }
        }

        lastEmissionTimestampMilliseconds = timestampMilliseconds
        defer {
            nextSequence &+= 1
        }
        return nextSequence
    }
}
