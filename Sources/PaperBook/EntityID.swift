import Foundation

public struct EntityID<Kind>: Hashable, Sendable {
    public let rawValue: UUID

    public init() {
        rawValue = UUID()
    }

    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}

extension EntityID: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = try container.decode(String.self)

        guard let identifier = UUID(uuidString: value) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Expected a UUID string.",
            )
        }

        rawValue = identifier
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue.uuidString.lowercased())
    }
}

extension EntityID: CustomStringConvertible {
    public var description: String {
        rawValue.uuidString.lowercased()
    }
}

public enum CaptureSessionIDTag: Sendable {}
public enum PageIDTag: Sendable {}
public enum ArtifactIDTag: Sendable {}
public enum CommitGroupIDTag: Sendable {}
public enum JobIDTag: Sendable {}

public typealias CaptureSessionID = EntityID<CaptureSessionIDTag>
public typealias PageID = EntityID<PageIDTag>
public typealias ArtifactID = EntityID<ArtifactIDTag>
public typealias CommitGroupID = EntityID<CommitGroupIDTag>
public typealias JobID = EntityID<JobIDTag>
