import Foundation
import PaperBook

enum CameraDeviceSelectionPolicy {
    static func ordered(
        _ devices: [CameraDeviceDescriptor],
    ) -> [CameraDeviceDescriptor] {
        devices.sorted { lhs, rhs in
            let lhsRank = rank(lhs.kind)
            let rhsRank = rank(rhs.kind)
            if lhsRank != rhsRank {
                return lhsRank < rhsRank
            }
            let nameComparison = lhs.name.localizedStandardCompare(rhs.name)
            if nameComparison != .orderedSame {
                return nameComparison == .orderedAscending
            }
            return lhs.id < rhs.id
        }
    }

    static func resolvedDeviceID(
        devices: [CameraDeviceDescriptor],
        requestedDeviceID: String?,
        preferredDeviceID: String? = nil,
    ) -> String? {
        let availableIDs = Set(devices.map(\.id))
        if let requestedDeviceID, availableIDs.contains(requestedDeviceID) {
            return requestedDeviceID
        }
        if let preferredDeviceID, availableIDs.contains(preferredDeviceID) {
            return preferredDeviceID
        }
        return ordered(devices).first?.id
    }

    private static func rank(_ kind: CameraDeviceKind) -> Int {
        switch kind {
        case .builtIn:
            0
        case .continuity:
            1
        }
    }
}
