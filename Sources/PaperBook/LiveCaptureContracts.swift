public enum LiveCaptureContractError: Error, Equatable, Sendable {
    case unsupportedSchemaVersion(Int)
    case emptyProfileID
    case nonPositiveValue(field: String)
    case nonFiniteValue(field: String)
    case normalizedValueOutOfRange(field: String)
    case invalidRange(field: String)
    case incompleteTemporalMetrics
}

public struct LiveCaptureProcessingParameters: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1
    public static let provisionalProfileID = "paperbook.live-capture.provisional.v1"

    public let schemaVersion: Int
    public let profileID: String
    public let analysisIntervalMilliseconds: UInt64
    public let minimumDocumentAreaRatio: Double
    public let minimumSharpness: Double
    public let minimumMeanLuminance: Double
    public let maximumMeanLuminance: Double
    public let maximumClippedHighlightRatio: Double
    public let maximumCrushedShadowRatio: Double
    public let maximumCornerMotion: Double
    public let maximumAreaChangeRatio: Double
    public let minimumIntersectionOverUnion: Double
    public let minimumConsecutiveQualifyingSamples: Int
    public let minimumStableDurationMilliseconds: UInt64

    public init(
        profileID: String,
        analysisIntervalMilliseconds: UInt64,
        minimumDocumentAreaRatio: Double,
        minimumSharpness: Double,
        minimumMeanLuminance: Double,
        maximumMeanLuminance: Double,
        maximumClippedHighlightRatio: Double,
        maximumCrushedShadowRatio: Double,
        maximumCornerMotion: Double,
        maximumAreaChangeRatio: Double,
        minimumIntersectionOverUnion: Double,
        minimumConsecutiveQualifyingSamples: Int,
        minimumStableDurationMilliseconds: UInt64,
    ) throws {
        guard profileID.contains(where: { !$0.isWhitespace }) else {
            throw LiveCaptureContractError.emptyProfileID
        }
        try LiveCaptureValidation.requirePositive(
            analysisIntervalMilliseconds,
            field: "analysisIntervalMilliseconds",
        )
        try LiveCaptureValidation.requireNormalized(
            minimumDocumentAreaRatio,
            field: "minimumDocumentAreaRatio",
        )
        try LiveCaptureValidation.requireNormalized(
            minimumSharpness,
            field: "minimumSharpness",
        )
        try LiveCaptureValidation.requireNormalized(
            minimumMeanLuminance,
            field: "minimumMeanLuminance",
        )
        try LiveCaptureValidation.requireNormalized(
            maximumMeanLuminance,
            field: "maximumMeanLuminance",
        )
        guard minimumMeanLuminance <= maximumMeanLuminance else {
            throw LiveCaptureContractError.invalidRange(
                field: "minimumMeanLuminance...maximumMeanLuminance",
            )
        }
        try LiveCaptureValidation.requireNormalized(
            maximumClippedHighlightRatio,
            field: "maximumClippedHighlightRatio",
        )
        try LiveCaptureValidation.requireNormalized(
            maximumCrushedShadowRatio,
            field: "maximumCrushedShadowRatio",
        )
        try LiveCaptureValidation.requireNormalized(
            maximumCornerMotion,
            field: "maximumCornerMotion",
        )
        try LiveCaptureValidation.requireNormalized(
            maximumAreaChangeRatio,
            field: "maximumAreaChangeRatio",
        )
        try LiveCaptureValidation.requireNormalized(
            minimumIntersectionOverUnion,
            field: "minimumIntersectionOverUnion",
        )
        try LiveCaptureValidation.requirePositive(
            minimumConsecutiveQualifyingSamples,
            field: "minimumConsecutiveQualifyingSamples",
        )
        try LiveCaptureValidation.requirePositive(
            minimumStableDurationMilliseconds,
            field: "minimumStableDurationMilliseconds",
        )

        self.init(
            schemaVersion: Self.currentSchemaVersion,
            profileID: profileID,
            analysisIntervalMilliseconds: analysisIntervalMilliseconds,
            minimumDocumentAreaRatio: minimumDocumentAreaRatio,
            minimumSharpness: minimumSharpness,
            minimumMeanLuminance: minimumMeanLuminance,
            maximumMeanLuminance: maximumMeanLuminance,
            maximumClippedHighlightRatio: maximumClippedHighlightRatio,
            maximumCrushedShadowRatio: maximumCrushedShadowRatio,
            maximumCornerMotion: maximumCornerMotion,
            maximumAreaChangeRatio: maximumAreaChangeRatio,
            minimumIntersectionOverUnion: minimumIntersectionOverUnion,
            minimumConsecutiveQualifyingSamples: minimumConsecutiveQualifyingSamples,
            minimumStableDurationMilliseconds: minimumStableDurationMilliseconds,
        )
    }

    public static func provisional() -> LiveCaptureProcessingParameters {
        LiveCaptureProcessingParameters(
            schemaVersion: currentSchemaVersion,
            profileID: provisionalProfileID,
            analysisIntervalMilliseconds: 150,
            minimumDocumentAreaRatio: 0.2,
            minimumSharpness: 0.5,
            minimumMeanLuminance: 0.2,
            maximumMeanLuminance: 0.85,
            maximumClippedHighlightRatio: 0.1,
            maximumCrushedShadowRatio: 0.15,
            maximumCornerMotion: 0.015,
            maximumAreaChangeRatio: 0.03,
            minimumIntersectionOverUnion: 0.95,
            minimumConsecutiveQualifyingSamples: 3,
            minimumStableDurationMilliseconds: 750,
        )
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)

        guard schemaVersion == Self.currentSchemaVersion else {
            throw LiveCaptureContractError.unsupportedSchemaVersion(schemaVersion)
        }

        try self.init(
            profileID: container.decode(String.self, forKey: .profileID),
            analysisIntervalMilliseconds: container.decode(
                UInt64.self,
                forKey: .analysisIntervalMilliseconds,
            ),
            minimumDocumentAreaRatio: container.decode(
                Double.self,
                forKey: .minimumDocumentAreaRatio,
            ),
            minimumSharpness: container.decode(
                Double.self,
                forKey: .minimumSharpness,
            ),
            minimumMeanLuminance: container.decode(
                Double.self,
                forKey: .minimumMeanLuminance,
            ),
            maximumMeanLuminance: container.decode(
                Double.self,
                forKey: .maximumMeanLuminance,
            ),
            maximumClippedHighlightRatio: container.decode(
                Double.self,
                forKey: .maximumClippedHighlightRatio,
            ),
            maximumCrushedShadowRatio: container.decode(
                Double.self,
                forKey: .maximumCrushedShadowRatio,
            ),
            maximumCornerMotion: container.decode(
                Double.self,
                forKey: .maximumCornerMotion,
            ),
            maximumAreaChangeRatio: container.decode(
                Double.self,
                forKey: .maximumAreaChangeRatio,
            ),
            minimumIntersectionOverUnion: container.decode(
                Double.self,
                forKey: .minimumIntersectionOverUnion,
            ),
            minimumConsecutiveQualifyingSamples: container.decode(
                Int.self,
                forKey: .minimumConsecutiveQualifyingSamples,
            ),
            minimumStableDurationMilliseconds: container.decode(
                UInt64.self,
                forKey: .minimumStableDurationMilliseconds,
            ),
        )
    }

    private init(
        schemaVersion: Int,
        profileID: String,
        analysisIntervalMilliseconds: UInt64,
        minimumDocumentAreaRatio: Double,
        minimumSharpness: Double,
        minimumMeanLuminance: Double,
        maximumMeanLuminance: Double,
        maximumClippedHighlightRatio: Double,
        maximumCrushedShadowRatio: Double,
        maximumCornerMotion: Double,
        maximumAreaChangeRatio: Double,
        minimumIntersectionOverUnion: Double,
        minimumConsecutiveQualifyingSamples: Int,
        minimumStableDurationMilliseconds: UInt64,
    ) {
        self.schemaVersion = schemaVersion
        self.profileID = profileID
        self.analysisIntervalMilliseconds = analysisIntervalMilliseconds
        self.minimumDocumentAreaRatio = minimumDocumentAreaRatio
        self.minimumSharpness = minimumSharpness
        self.minimumMeanLuminance = minimumMeanLuminance
        self.maximumMeanLuminance = maximumMeanLuminance
        self.maximumClippedHighlightRatio = maximumClippedHighlightRatio
        self.maximumCrushedShadowRatio = maximumCrushedShadowRatio
        self.maximumCornerMotion = maximumCornerMotion
        self.maximumAreaChangeRatio = maximumAreaChangeRatio
        self.minimumIntersectionOverUnion = minimumIntersectionOverUnion
        self.minimumConsecutiveQualifyingSamples = minimumConsecutiveQualifyingSamples
        self.minimumStableDurationMilliseconds = minimumStableDurationMilliseconds
    }
}

// Coordinate names follow the conventional x/y geometry contract.
// swiftlint:disable identifier_name
public struct NormalizedPoint: Equatable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) throws {
        try LiveCaptureValidation.requireNormalized(x, field: "x")
        try LiveCaptureValidation.requireNormalized(y, field: "y")
        self.x = x
        self.y = y
    }
}

// swiftlint:enable identifier_name

public struct NormalizedQuadrilateral: Equatable, Sendable {
    public let topLeft: NormalizedPoint
    public let topRight: NormalizedPoint
    public let bottomRight: NormalizedPoint
    public let bottomLeft: NormalizedPoint

    public init(
        topLeft: NormalizedPoint,
        topRight: NormalizedPoint,
        bottomRight: NormalizedPoint,
        bottomLeft: NormalizedPoint,
    ) {
        self.topLeft = topLeft
        self.topRight = topRight
        self.bottomRight = bottomRight
        self.bottomLeft = bottomLeft
    }
}

public struct LiveCaptureMetrics: Equatable, Sendable {
    public let documentAreaRatio: Double
    public let sharpness: Double
    public let meanLuminance: Double
    public let clippedHighlightRatio: Double
    public let crushedShadowRatio: Double
    public let cornerMotion: Double?
    public let areaChangeRatio: Double?
    public let intersectionOverUnion: Double?

    public init(
        documentAreaRatio: Double,
        sharpness: Double,
        meanLuminance: Double,
        clippedHighlightRatio: Double,
        crushedShadowRatio: Double,
        cornerMotion: Double?,
        areaChangeRatio: Double?,
        intersectionOverUnion: Double?,
    ) throws {
        try LiveCaptureValidation.requireNormalized(
            documentAreaRatio,
            field: "documentAreaRatio",
        )
        try LiveCaptureValidation.requireNormalized(sharpness, field: "sharpness")
        try LiveCaptureValidation.requireNormalized(
            meanLuminance,
            field: "meanLuminance",
        )
        try LiveCaptureValidation.requireNormalized(
            clippedHighlightRatio,
            field: "clippedHighlightRatio",
        )
        try LiveCaptureValidation.requireNormalized(
            crushedShadowRatio,
            field: "crushedShadowRatio",
        )
        try LiveCaptureValidation.requireOptionalNormalized(
            cornerMotion,
            field: "cornerMotion",
        )
        try LiveCaptureValidation.requireOptionalNormalized(
            areaChangeRatio,
            field: "areaChangeRatio",
        )
        try LiveCaptureValidation.requireOptionalNormalized(
            intersectionOverUnion,
            field: "intersectionOverUnion",
        )

        let temporalValueCount = [
            cornerMotion,
            areaChangeRatio,
            intersectionOverUnion,
        ].compactMap(\.self).count
        guard temporalValueCount == 0 || temporalValueCount == 3 else {
            throw LiveCaptureContractError.incompleteTemporalMetrics
        }

        self.documentAreaRatio = documentAreaRatio
        self.sharpness = sharpness
        self.meanLuminance = meanLuminance
        self.clippedHighlightRatio = clippedHighlightRatio
        self.crushedShadowRatio = crushedShadowRatio
        self.cornerMotion = cornerMotion
        self.areaChangeRatio = areaChangeRatio
        self.intersectionOverUnion = intersectionOverUnion
    }
}

public struct LiveCaptureObservation: Equatable, Sendable {
    public let quadrilateral: NormalizedQuadrilateral
    public let visionConfidence: Double
    public let metrics: LiveCaptureMetrics

    public init(
        quadrilateral: NormalizedQuadrilateral,
        visionConfidence: Double,
        metrics: LiveCaptureMetrics,
    ) throws {
        try LiveCaptureValidation.requireNormalized(
            visionConfidence,
            field: "visionConfidence",
        )
        self.quadrilateral = quadrilateral
        self.visionConfidence = visionConfidence
        self.metrics = metrics
    }
}

public enum LiveCaptureAdjustmentReason: String, Codable, Hashable, Sendable {
    case insufficientHistory
    case documentTooSmall
    case documentMoving
    case insufficientSharpness
    case tooDark
    case tooBright
    case clippedHighlights
    case crushedShadows
}

public enum LiveCaptureAnalysisResult: Equatable, Sendable {
    case noDocument
    case adjusting(
        observation: LiveCaptureObservation,
        reasons: Set<LiveCaptureAdjustmentReason>,
    )
    case ready(observation: LiveCaptureObservation)

    public static func classify(
        observation: LiveCaptureObservation?,
        using parameters: LiveCaptureProcessingParameters,
    ) -> LiveCaptureAnalysisResult {
        guard let observation else {
            return .noDocument
        }

        let metrics = observation.metrics
        var reasons: Set<LiveCaptureAdjustmentReason> = []

        if metrics.documentAreaRatio < parameters.minimumDocumentAreaRatio {
            reasons.insert(.documentTooSmall)
        }
        if metrics.sharpness < parameters.minimumSharpness {
            reasons.insert(.insufficientSharpness)
        }
        if metrics.meanLuminance < parameters.minimumMeanLuminance {
            reasons.insert(.tooDark)
        }
        if metrics.meanLuminance > parameters.maximumMeanLuminance {
            reasons.insert(.tooBright)
        }
        if metrics.clippedHighlightRatio > parameters.maximumClippedHighlightRatio {
            reasons.insert(.clippedHighlights)
        }
        if metrics.crushedShadowRatio > parameters.maximumCrushedShadowRatio {
            reasons.insert(.crushedShadows)
        }

        if
            let cornerMotion = metrics.cornerMotion,
            let areaChangeRatio = metrics.areaChangeRatio,
            let intersectionOverUnion = metrics.intersectionOverUnion
        {
            if cornerMotion > parameters.maximumCornerMotion
                || areaChangeRatio > parameters.maximumAreaChangeRatio
                || intersectionOverUnion < parameters.minimumIntersectionOverUnion
            {
                reasons.insert(.documentMoving)
            }
        } else {
            reasons.insert(.insufficientHistory)
        }

        guard reasons.isEmpty else {
            return .adjusting(observation: observation, reasons: reasons)
        }
        return .ready(observation: observation)
    }
}

public struct LiveCaptureAnalysisSample: Equatable, Sendable {
    public let generation: UInt64
    public let observedAtMilliseconds: UInt64
    public let result: LiveCaptureAnalysisResult

    public init(
        generation: UInt64,
        observedAtMilliseconds: UInt64,
        result: LiveCaptureAnalysisResult,
    ) {
        self.generation = generation
        self.observedAtMilliseconds = observedAtMilliseconds
        self.result = result
    }
}

private enum LiveCaptureValidation {
    static func requirePositive(_ value: UInt64, field: String) throws {
        guard value > 0 else {
            throw LiveCaptureContractError.nonPositiveValue(field: field)
        }
    }

    static func requirePositive(_ value: Int, field: String) throws {
        guard value > 0 else {
            throw LiveCaptureContractError.nonPositiveValue(field: field)
        }
    }

    static func requireNormalized(_ value: Double, field: String) throws {
        guard value.isFinite else {
            throw LiveCaptureContractError.nonFiniteValue(field: field)
        }
        guard (0 ... 1).contains(value) else {
            throw LiveCaptureContractError.normalizedValueOutOfRange(field: field)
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
