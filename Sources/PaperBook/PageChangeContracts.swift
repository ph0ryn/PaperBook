// Page-change contracts stay together so versioned parameters and state remain auditable.
// swiftlint:disable file_length
public enum PageChangeContractError: Error, Equatable, Sendable {
    case unsupportedSchemaVersion(Int)
    case emptyProfileID
    case invalidNormalizedImageDimension(Int)
    case normalizedValueOutOfRange(field: String)
    case nonFiniteValue(field: String)
    case nonPositiveValue(field: String)
}

public struct PageChangeDetectionParameters: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 2
    public static let provisionalProfileID =
        "paperbook.page-change.provisional.v2"

    public let schemaVersion: Int
    public let profileID: String
    public let normalizedImageDimension: Int
    public let centralRegionInsetRatio: Double
    public let minimumReferenceLuminanceDifference: Double
    public let minimumReferencePerceptualHashDistance: Double
    public let maximumCandidateLuminanceDifference: Double
    public let maximumCandidatePerceptualHashDistance: Double
    public let minimumPostCaptureDelayMilliseconds: UInt64
    public let minimumConsecutiveChangedSamples: Int
    public let minimumChangedDurationMilliseconds: UInt64

    // swiftlint:disable:next function_body_length
    public init(
        profileID: String,
        normalizedImageDimension: Int,
        centralRegionInsetRatio: Double,
        minimumReferenceLuminanceDifference: Double,
        minimumReferencePerceptualHashDistance: Double,
        maximumCandidateLuminanceDifference: Double,
        maximumCandidatePerceptualHashDistance: Double,
        minimumPostCaptureDelayMilliseconds: UInt64 = 1000,
        minimumConsecutiveChangedSamples: Int,
        minimumChangedDurationMilliseconds: UInt64,
    ) throws {
        guard profileID.contains(where: { !$0.isWhitespace }) else {
            throw PageChangeContractError.emptyProfileID
        }
        guard normalizedImageDimension >= 9 else {
            throw PageChangeContractError.invalidNormalizedImageDimension(
                normalizedImageDimension,
            )
        }
        try PageChangeContractValidation.requireNormalized(
            centralRegionInsetRatio,
            field: "centralRegionInsetRatio",
        )
        guard centralRegionInsetRatio < 0.5 else {
            throw PageChangeContractError.normalizedValueOutOfRange(
                field: "centralRegionInsetRatio",
            )
        }
        try PageChangeContractValidation.requireNormalized(
            minimumReferenceLuminanceDifference,
            field: "minimumReferenceLuminanceDifference",
        )
        try PageChangeContractValidation.requireNormalized(
            minimumReferencePerceptualHashDistance,
            field: "minimumReferencePerceptualHashDistance",
        )
        try PageChangeContractValidation.requireNormalized(
            maximumCandidateLuminanceDifference,
            field: "maximumCandidateLuminanceDifference",
        )
        try PageChangeContractValidation.requireNormalized(
            maximumCandidatePerceptualHashDistance,
            field: "maximumCandidatePerceptualHashDistance",
        )
        try PageChangeContractValidation.requirePositive(
            minimumPostCaptureDelayMilliseconds,
            field: "minimumPostCaptureDelayMilliseconds",
        )
        try PageChangeContractValidation.requirePositive(
            minimumConsecutiveChangedSamples,
            field: "minimumConsecutiveChangedSamples",
        )
        try PageChangeContractValidation.requirePositive(
            minimumChangedDurationMilliseconds,
            field: "minimumChangedDurationMilliseconds",
        )

        self.init(
            schemaVersion: Self.currentSchemaVersion,
            profileID: profileID,
            normalizedImageDimension: normalizedImageDimension,
            centralRegionInsetRatio: centralRegionInsetRatio,
            minimumReferenceLuminanceDifference:
            minimumReferenceLuminanceDifference,
            minimumReferencePerceptualHashDistance:
            minimumReferencePerceptualHashDistance,
            maximumCandidateLuminanceDifference:
            maximumCandidateLuminanceDifference,
            maximumCandidatePerceptualHashDistance:
            maximumCandidatePerceptualHashDistance,
            minimumPostCaptureDelayMilliseconds:
            minimumPostCaptureDelayMilliseconds,
            minimumConsecutiveChangedSamples:
            minimumConsecutiveChangedSamples,
            minimumChangedDurationMilliseconds:
            minimumChangedDurationMilliseconds,
        )
    }

    public static func provisional() -> PageChangeDetectionParameters {
        PageChangeDetectionParameters(
            schemaVersion: currentSchemaVersion,
            profileID: provisionalProfileID,
            normalizedImageDimension: 64,
            centralRegionInsetRatio: 0.15,
            minimumReferenceLuminanceDifference: 0.08,
            minimumReferencePerceptualHashDistance: 0.18,
            maximumCandidateLuminanceDifference: 0.04,
            maximumCandidatePerceptualHashDistance: 0.1,
            minimumPostCaptureDelayMilliseconds: 1000,
            minimumConsecutiveChangedSamples: 3,
            minimumChangedDurationMilliseconds: 500,
        )
    }

    // swiftlint:disable:next function_body_length
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let schemaVersion = try container.decode(
            Int.self,
            forKey: .schemaVersion,
        )
        guard schemaVersion == Self.currentSchemaVersion else {
            throw PageChangeContractError.unsupportedSchemaVersion(
                schemaVersion,
            )
        }

        try self.init(
            profileID: container.decode(
                String.self,
                forKey: .profileID,
            ),
            normalizedImageDimension: container.decode(
                Int.self,
                forKey: .normalizedImageDimension,
            ),
            centralRegionInsetRatio: container.decode(
                Double.self,
                forKey: .centralRegionInsetRatio,
            ),
            minimumReferenceLuminanceDifference: container.decode(
                Double.self,
                forKey: .minimumReferenceLuminanceDifference,
            ),
            minimumReferencePerceptualHashDistance: container.decode(
                Double.self,
                forKey: .minimumReferencePerceptualHashDistance,
            ),
            maximumCandidateLuminanceDifference: container.decode(
                Double.self,
                forKey: .maximumCandidateLuminanceDifference,
            ),
            maximumCandidatePerceptualHashDistance: container.decode(
                Double.self,
                forKey: .maximumCandidatePerceptualHashDistance,
            ),
            minimumPostCaptureDelayMilliseconds: container.decode(
                UInt64.self,
                forKey: .minimumPostCaptureDelayMilliseconds,
            ),
            minimumConsecutiveChangedSamples: container.decode(
                Int.self,
                forKey: .minimumConsecutiveChangedSamples,
            ),
            minimumChangedDurationMilliseconds: container.decode(
                UInt64.self,
                forKey: .minimumChangedDurationMilliseconds,
            ),
        )
    }

    private init(
        schemaVersion: Int,
        profileID: String,
        normalizedImageDimension: Int,
        centralRegionInsetRatio: Double,
        minimumReferenceLuminanceDifference: Double,
        minimumReferencePerceptualHashDistance: Double,
        maximumCandidateLuminanceDifference: Double,
        maximumCandidatePerceptualHashDistance: Double,
        minimumPostCaptureDelayMilliseconds: UInt64,
        minimumConsecutiveChangedSamples: Int,
        minimumChangedDurationMilliseconds: UInt64,
    ) {
        self.schemaVersion = schemaVersion
        self.profileID = profileID
        self.normalizedImageDimension = normalizedImageDimension
        self.centralRegionInsetRatio = centralRegionInsetRatio
        self.minimumReferenceLuminanceDifference =
            minimumReferenceLuminanceDifference
        self.minimumReferencePerceptualHashDistance =
            minimumReferencePerceptualHashDistance
        self.maximumCandidateLuminanceDifference =
            maximumCandidateLuminanceDifference
        self.maximumCandidatePerceptualHashDistance =
            maximumCandidatePerceptualHashDistance
        self.minimumPostCaptureDelayMilliseconds =
            minimumPostCaptureDelayMilliseconds
        self.minimumConsecutiveChangedSamples =
            minimumConsecutiveChangedSamples
        self.minimumChangedDurationMilliseconds =
            minimumChangedDurationMilliseconds
    }
}

public struct PostCaptureDelayGate: Equatable, Sendable {
    public let minimumDelayMilliseconds: UInt64

    private var latestCaptureMilliseconds: UInt64?

    public init(minimumDelayMilliseconds: UInt64 = 1000) throws {
        try PageChangeContractValidation.requirePositive(
            minimumDelayMilliseconds,
            field: "minimumDelayMilliseconds",
        )
        self.minimumDelayMilliseconds = minimumDelayMilliseconds
    }

    public init(parameters: PageChangeDetectionParameters) {
        minimumDelayMilliseconds =
            parameters.minimumPostCaptureDelayMilliseconds
    }

    public mutating func recordCaptureSuccess(
        at capturedAtMilliseconds: UInt64,
    ) {
        latestCaptureMilliseconds = capturedAtMilliseconds
    }

    public func admitsEvaluation(
        at observedAtMilliseconds: UInt64,
    ) -> Bool {
        guard let latestCaptureMilliseconds else {
            return true
        }
        guard observedAtMilliseconds >= latestCaptureMilliseconds else {
            return false
        }
        return observedAtMilliseconds - latestCaptureMilliseconds
            >= minimumDelayMilliseconds
    }

    public mutating func reset() {
        latestCaptureMilliseconds = nil
    }
}

public struct PageChangeMetrics: Equatable, Sendable {
    public let referenceLuminanceDifference: Double
    public let referencePerceptualHashDistance: Double
    public let candidateLuminanceDifference: Double?
    public let candidatePerceptualHashDistance: Double?

    public init(
        referenceLuminanceDifference: Double,
        referencePerceptualHashDistance: Double,
        candidateLuminanceDifference: Double?,
        candidatePerceptualHashDistance: Double?,
    ) throws {
        try PageChangeContractValidation.requireNormalized(
            referenceLuminanceDifference,
            field: "referenceLuminanceDifference",
        )
        try PageChangeContractValidation.requireNormalized(
            referencePerceptualHashDistance,
            field: "referencePerceptualHashDistance",
        )
        try PageChangeContractValidation.requireOptionalNormalized(
            candidateLuminanceDifference,
            field: "candidateLuminanceDifference",
        )
        try PageChangeContractValidation.requireOptionalNormalized(
            candidatePerceptualHashDistance,
            field: "candidatePerceptualHashDistance",
        )

        self.referenceLuminanceDifference =
            referenceLuminanceDifference
        self.referencePerceptualHashDistance =
            referencePerceptualHashDistance
        self.candidateLuminanceDifference =
            candidateLuminanceDifference
        self.candidatePerceptualHashDistance =
            candidatePerceptualHashDistance
    }
}

public enum PageChangeIndeterminateReason: Equatable, Sendable {
    case referenceNotSet
    case documentNotDetected
    case conflictingEvidence
    case candidateUnstable
    case nonMonotonicTimestamp
}

public enum PageChangeEvaluationState: Equatable, Sendable {
    case samePage
    case indeterminate(PageChangeIndeterminateReason)
    case changeCandidate(
        consecutiveSampleCount: Int,
        changedDurationMilliseconds: UInt64,
    )
    case changeConfirmed
}

public struct PageChangeEvaluation: Equatable, Sendable {
    public let state: PageChangeEvaluationState
    public let metrics: PageChangeMetrics?

    public init(
        state: PageChangeEvaluationState,
        metrics: PageChangeMetrics? = nil,
    ) {
        self.state = state
        self.metrics = metrics
    }
}

public struct PageChangeConfirmationTracker: Equatable, Sendable {
    public let minimumConsecutiveChangedSamples: Int
    public let minimumChangedDurationMilliseconds: UInt64

    private var consecutiveChangedSampleCount = 0
    private var changedSinceMilliseconds: UInt64?
    private var latestSampleMilliseconds: UInt64?
    private var isConfirmed = false

    public init(
        minimumConsecutiveChangedSamples: Int,
        minimumChangedDurationMilliseconds: UInt64,
    ) throws {
        try PageChangeContractValidation.requirePositive(
            minimumConsecutiveChangedSamples,
            field: "minimumConsecutiveChangedSamples",
        )
        try PageChangeContractValidation.requirePositive(
            minimumChangedDurationMilliseconds,
            field: "minimumChangedDurationMilliseconds",
        )
        self.minimumConsecutiveChangedSamples =
            minimumConsecutiveChangedSamples
        self.minimumChangedDurationMilliseconds =
            minimumChangedDurationMilliseconds
    }

    public init(parameters: PageChangeDetectionParameters) {
        minimumConsecutiveChangedSamples =
            parameters.minimumConsecutiveChangedSamples
        minimumChangedDurationMilliseconds =
            parameters.minimumChangedDurationMilliseconds
    }

    public mutating func recordChanged(
        at observedAtMilliseconds: UInt64,
    ) -> PageChangeEvaluationState {
        guard !isConfirmed else {
            return .changeConfirmed
        }
        // swiftlint:disable opening_brace
        if let latestSampleMilliseconds,
           observedAtMilliseconds <= latestSampleMilliseconds
        {
            reset()
            return .indeterminate(.nonMonotonicTimestamp)
        }
        // swiftlint:enable opening_brace

        if consecutiveChangedSampleCount == 0 {
            changedSinceMilliseconds = observedAtMilliseconds
        }
        consecutiveChangedSampleCount += 1
        latestSampleMilliseconds = observedAtMilliseconds

        let changedDuration = observedAtMilliseconds
            - (changedSinceMilliseconds ?? observedAtMilliseconds)
        guard
            consecutiveChangedSampleCount
            >= minimumConsecutiveChangedSamples,
            changedDuration >= minimumChangedDurationMilliseconds
        else {
            return .changeCandidate(
                consecutiveSampleCount: consecutiveChangedSampleCount,
                changedDurationMilliseconds: changedDuration,
            )
        }

        isConfirmed = true
        return .changeConfirmed
    }

    public mutating func reset() {
        consecutiveChangedSampleCount = 0
        changedSinceMilliseconds = nil
        latestSampleMilliseconds = nil
        isConfirmed = false
    }
}

private enum PageChangeContractValidation {
    static func requirePositive(
        _ value: Int,
        field: String,
    ) throws {
        guard value > 0 else {
            throw PageChangeContractError.nonPositiveValue(field: field)
        }
    }

    static func requirePositive(
        _ value: UInt64,
        field: String,
    ) throws {
        guard value > 0 else {
            throw PageChangeContractError.nonPositiveValue(field: field)
        }
    }

    static func requireNormalized(
        _ value: Double,
        field: String,
    ) throws {
        guard value.isFinite else {
            throw PageChangeContractError.nonFiniteValue(field: field)
        }
        guard (0 ... 1).contains(value) else {
            throw PageChangeContractError.normalizedValueOutOfRange(
                field: field,
            )
        }
    }

    static func requireOptionalNormalized(
        _ value: Double?,
        field: String,
    ) throws {
        guard let value else {
            return
        }
        try requireNormalized(value, field: field)
    }
}
