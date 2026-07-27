import Foundation
@testable import PaperBook
import Testing

struct LiveCaptureContractsTests {
    @Test func `provisional parameters are explicit and round trip`() throws {
        let parameters = LiveCaptureProcessingParameters.provisional()

        #expect(
            parameters.schemaVersion
                == LiveCaptureProcessingParameters.currentSchemaVersion,
        )
        #expect(
            parameters.profileID
                == LiveCaptureProcessingParameters.provisionalProfileID,
        )
        #expect(parameters.profileID == "paperbook.live-capture.provisional.v2")
        #expect(parameters.minimumSharpness == 0.3)
        #expect(parameters.analysisIntervalMilliseconds > 0)
        #expect(parameters.minimumConsecutiveQualifyingSamples > 0)
        #expect(parameters.minimumStableDurationMilliseconds > 0)

        let encoded = try CanonicalJSON.encode(parameters)
        let decoded = try CanonicalJSON.decode(
            LiveCaptureProcessingParameters.self,
            from: encoded,
        )
        #expect(decoded == parameters)
    }

    @Test func `parameter decoding requires an explicit profile identifier`() throws {
        let encoded = try CanonicalJSON.encode(
            LiveCaptureProcessingParameters.provisional(),
        )
        var object = try #require(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any],
        )
        object.removeValue(forKey: "profileID")
        let missingProfile = try JSONSerialization.data(withJSONObject: object)

        do {
            _ = try CanonicalJSON.decode(
                LiveCaptureProcessingParameters.self,
                from: missingProfile,
            )
            Issue.record("Parameters without a profile identifier decoded.")
        } catch let error as DecodingError {
            guard case let .keyNotFound(key, _) = error else {
                Issue.record("Expected a missing-key error, received \(error).")
                return
            }
            #expect(key.stringValue == "profileID")
        }
    }

    @Test func `parameter decoding rejects an unsupported schema version`() throws {
        let encoded = try CanonicalJSON.encode(
            LiveCaptureProcessingParameters.provisional(),
        )
        var object = try #require(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any],
        )
        let unsupportedVersion =
            LiveCaptureProcessingParameters.currentSchemaVersion + 1
        object["schemaVersion"] = unsupportedVersion
        let unsupported = try JSONSerialization.data(withJSONObject: object)

        do {
            _ = try CanonicalJSON.decode(
                LiveCaptureProcessingParameters.self,
                from: unsupported,
            )
            Issue.record("Parameters with an unsupported version decoded.")
        } catch let error as LiveCaptureContractError {
            #expect(error == .unsupportedSchemaVersion(unsupportedVersion))
        }
    }

    @Test func `parameter validation rejects invalid ranges`() throws {
        do {
            _ = try makeParameters(minimumSharpness: .nan)
            Issue.record("A non-finite threshold was accepted.")
        } catch let error as LiveCaptureContractError {
            #expect(error == .nonFiniteValue(field: "minimumSharpness"))
        }

        do {
            _ = try makeParameters(
                minimumMeanLuminance: 0.8,
                maximumMeanLuminance: 0.2,
            )
            Issue.record("An inverted luminance range was accepted.")
        } catch let error as LiveCaptureContractError {
            #expect(
                error == .invalidRange(
                    field: "minimumMeanLuminance...maximumMeanLuminance",
                ),
            )
        }

        do {
            _ = try makeParameters(minimumConsecutiveQualifyingSamples: 0)
            Issue.record("A zero sample requirement was accepted.")
        } catch let error as LiveCaptureContractError {
            #expect(
                error == .nonPositiveValue(
                    field: "minimumConsecutiveQualifyingSamples",
                ),
            )
        }
    }

    @Test func `normalized contracts reject invalid and incomplete values`() throws {
        do {
            _ = try NormalizedPoint(x: -0.01, y: 0.5)
            Issue.record("An out-of-range point was accepted.")
        } catch let error as LiveCaptureContractError {
            #expect(error == .normalizedValueOutOfRange(field: "x"))
        }

        do {
            _ = try makeMetrics(
                cornerMotion: 0.01,
                areaChangeRatio: nil,
                intersectionOverUnion: nil,
            )
            Issue.record("Incomplete temporal metrics were accepted.")
        } catch let error as LiveCaptureContractError {
            #expect(error == .incompleteTemporalMetrics)
        }

        do {
            _ = try makeObservation(visionConfidence: 1.01)
            Issue.record("An out-of-range Vision confidence was accepted.")
        } catch let error as LiveCaptureContractError {
            #expect(
                error == .normalizedValueOutOfRange(
                    field: "visionConfidence",
                ),
            )
        }
    }

    @Test func `classification has no hidden analyzer thresholds`() throws {
        let parameters = try makeParameters()

        #expect(
            LiveCaptureAnalysisResult.classify(
                observation: nil,
                using: parameters,
            ) == .noDocument,
        )

        let firstObservation = try makeObservation(
            cornerMotion: nil,
            areaChangeRatio: nil,
            intersectionOverUnion: nil,
        )
        let firstResult = LiveCaptureAnalysisResult.classify(
            observation: firstObservation,
            using: parameters,
        )
        guard case let .adjusting(_, reasons) = firstResult else {
            Issue.record("An observation without temporal history was ready.")
            return
        }
        #expect(reasons == [.insufficientHistory])

        let poorAndMoving = try makeObservation(
            sharpness: 0.2,
            meanLuminance: 0.1,
            cornerMotion: 0.2,
            areaChangeRatio: 0.2,
            intersectionOverUnion: 0.5,
        )
        let adjustingResult = LiveCaptureAnalysisResult.classify(
            observation: poorAndMoving,
            using: parameters,
        )
        guard case let .adjusting(_, reasons) = adjustingResult else {
            Issue.record("A moving, low-quality observation was ready.")
            return
        }
        #expect(reasons.contains(.documentMoving))
        #expect(!reasons.contains(.insufficientSharpness))
        #expect(reasons.contains(.tooDark))

        let lowSharpnessStable = try makeObservation(sharpness: 0.01)
        #expect(
            LiveCaptureAnalysisResult.classify(
                observation: lowSharpnessStable,
                using: parameters,
            ) == .ready(observation: lowSharpnessStable),
        )

        let readyObservation = try makeObservation()
        #expect(
            LiveCaptureAnalysisResult.classify(
                observation: readyObservation,
                using: parameters,
            ) == .ready(observation: readyObservation),
        )

        let lowConfidenceObservation = try makeObservation(
            visionConfidence: 0.1,
        )
        #expect(
            LiveCaptureAnalysisResult.classify(
                observation: lowConfidenceObservation,
                using: parameters,
            ) == .ready(observation: lowConfidenceObservation),
        )
    }
}

func makeParameters(
    profileID: String = "tests.live-capture.v1",
    analysisIntervalMilliseconds: UInt64 = 100,
    minimumDocumentAreaRatio: Double = 0.2,
    minimumSharpness: Double = 0.5,
    minimumMeanLuminance: Double = 0.2,
    maximumMeanLuminance: Double = 0.8,
    maximumClippedHighlightRatio: Double = 0.1,
    maximumCrushedShadowRatio: Double = 0.1,
    maximumCornerMotion: Double = 0.02,
    maximumAreaChangeRatio: Double = 0.04,
    minimumIntersectionOverUnion: Double = 0.9,
    minimumConsecutiveQualifyingSamples: Int = 3,
    minimumStableDurationMilliseconds: UInt64 = 500,
) throws -> LiveCaptureProcessingParameters {
    try LiveCaptureProcessingParameters(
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

func makeMetrics(
    documentAreaRatio: Double = 0.6,
    sharpness: Double = 0.8,
    meanLuminance: Double = 0.5,
    clippedHighlightRatio: Double = 0.02,
    crushedShadowRatio: Double = 0.02,
    cornerMotion: Double? = 0.005,
    areaChangeRatio: Double? = 0.01,
    intersectionOverUnion: Double? = 0.98,
) throws -> LiveCaptureMetrics {
    try LiveCaptureMetrics(
        documentAreaRatio: documentAreaRatio,
        sharpness: sharpness,
        meanLuminance: meanLuminance,
        clippedHighlightRatio: clippedHighlightRatio,
        crushedShadowRatio: crushedShadowRatio,
        cornerMotion: cornerMotion,
        areaChangeRatio: areaChangeRatio,
        intersectionOverUnion: intersectionOverUnion,
    )
}

func makeObservation(
    visionConfidence: Double = 0.9,
    documentAreaRatio: Double = 0.6,
    sharpness: Double = 0.8,
    meanLuminance: Double = 0.5,
    clippedHighlightRatio: Double = 0.02,
    crushedShadowRatio: Double = 0.02,
    cornerMotion: Double? = 0.005,
    areaChangeRatio: Double? = 0.01,
    intersectionOverUnion: Double? = 0.98,
) throws -> LiveCaptureObservation {
    let quadrilateral = try NormalizedQuadrilateral(
        topLeft: NormalizedPoint(x: 0.1, y: 0.9),
        topRight: NormalizedPoint(x: 0.9, y: 0.9),
        bottomRight: NormalizedPoint(x: 0.9, y: 0.1),
        bottomLeft: NormalizedPoint(x: 0.1, y: 0.1),
    )
    let metrics = try makeMetrics(
        documentAreaRatio: documentAreaRatio,
        sharpness: sharpness,
        meanLuminance: meanLuminance,
        clippedHighlightRatio: clippedHighlightRatio,
        crushedShadowRatio: crushedShadowRatio,
        cornerMotion: cornerMotion,
        areaChangeRatio: areaChangeRatio,
        intersectionOverUnion: intersectionOverUnion,
    )
    return try LiveCaptureObservation(
        quadrilateral: quadrilateral,
        visionConfidence: visionConfidence,
        metrics: metrics,
    )
}
