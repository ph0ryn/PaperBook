struct CameraPhotoCaptureTracker {
    private(set) var requestID: Int64?

    mutating func begin(requestID: Int64) -> Bool {
        guard self.requestID == nil else {
            return false
        }

        self.requestID = requestID
        return true
    }

    mutating func complete(requestID: Int64) -> Bool {
        guard self.requestID == requestID else {
            return false
        }

        self.requestID = nil
        return true
    }

    mutating func cancel() -> Int64? {
        defer {
            requestID = nil
        }
        return requestID
    }
}
