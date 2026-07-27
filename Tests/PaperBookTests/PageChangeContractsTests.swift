import Foundation
import PaperBook
import Testing

struct PageChangeContractsTests {
    @Test func `provisional parameters have an explicit versioned identity`() {
        let parameters = PageChangeDetectionParameters.provisional()

        #expect(
            parameters.schemaVersion
                == PageChangeDetectionParameters.currentSchemaVersion,
        )
        #expect(parameters.schemaVersion == 2)
        #expect(
            parameters.profileID
                == PageChangeDetectionParameters.provisionalProfileID,
        )
        #expect(parameters.profileID.contains("provisional"))
        #expect(parameters.profileID.hasSuffix(".v2"))
        #expect(parameters.minimumPostCaptureDelayMilliseconds == 1000)
    }

    @Test func `parameters reject an unusable normalized image dimension`() {
        #expect(throws: PageChangeContractError.self) {
            _ = try parameters(normalizedImageDimension: 8)
        }
    }

    @Test func `parameters reject a central inset that removes the image`() {
        #expect(
            throws: PageChangeContractError
                .normalizedValueOutOfRange(
                    field: "centralRegionInsetRatio",
                ),
        ) {
            _ = try parameters(centralRegionInsetRatio: 0.5)
        }
    }

    @Test func `decoder rejects an unsupported schema version`() throws {
        let encoded = try JSONEncoder().encode(
            PageChangeDetectionParameters.provisional(),
        )
        let object = try #require(
            JSONSerialization.jsonObject(with: encoded)
                as? [String: Any],
        )
        var changedObject = object
        changedObject["schemaVersion"] = 99
        let changedData = try JSONSerialization.data(
            withJSONObject: changedObject,
            options: [.sortedKeys],
        )

        #expect(
            throws: PageChangeContractError
                .unsupportedSchemaVersion(99),
        ) {
            _ = try JSONDecoder().decode(
                PageChangeDetectionParameters.self,
                from: changedData,
            )
        }
    }

    @Test func `same page evidence can reset change confirmation forever`() throws {
        var tracker = try PageChangeConfirmationTracker(
            minimumConsecutiveChangedSamples: 2,
            minimumChangedDurationMilliseconds: 100,
        )

        for index in 0 ..< 10000 {
            _ = tracker.recordChanged(
                at: UInt64((index * 200) + 1),
            )
            tracker.reset()
        }

        #expect(
            tracker.recordChanged(at: 2_000_001)
                == .changeCandidate(
                    consecutiveSampleCount: 1,
                    changedDurationMilliseconds: 0,
                ),
        )
    }

    @Test func `sample count alone does not confirm a page change`() throws {
        var tracker = try PageChangeConfirmationTracker(
            minimumConsecutiveChangedSamples: 2,
            minimumChangedDurationMilliseconds: 100,
        )

        #expect(
            tracker.recordChanged(at: 1000)
                == .changeCandidate(
                    consecutiveSampleCount: 1,
                    changedDurationMilliseconds: 0,
                ),
        )
        #expect(
            tracker.recordChanged(at: 1099)
                == .changeCandidate(
                    consecutiveSampleCount: 2,
                    changedDurationMilliseconds: 99,
                ),
        )
    }

    @Test func `duration alone does not confirm a page change`() throws {
        var tracker = try PageChangeConfirmationTracker(
            minimumConsecutiveChangedSamples: 3,
            minimumChangedDurationMilliseconds: 100,
        )

        _ = tracker.recordChanged(at: 1000)
        #expect(
            tracker.recordChanged(at: 1100)
                == .changeCandidate(
                    consecutiveSampleCount: 2,
                    changedDurationMilliseconds: 100,
                ),
        )
    }

    @Test func `count and duration boundaries confirm exactly`() throws {
        var tracker = try PageChangeConfirmationTracker(
            minimumConsecutiveChangedSamples: 3,
            minimumChangedDurationMilliseconds: 100,
        )

        _ = tracker.recordChanged(at: 1000)
        _ = tracker.recordChanged(at: 1050)
        #expect(tracker.recordChanged(at: 1100) == .changeConfirmed)
        #expect(tracker.recordChanged(at: 1150) == .changeConfirmed)
    }

    @Test func `reset discards partial confirmation history`() throws {
        var tracker = try PageChangeConfirmationTracker(
            minimumConsecutiveChangedSamples: 2,
            minimumChangedDurationMilliseconds: 100,
        )

        _ = tracker.recordChanged(at: 1000)
        tracker.reset()

        #expect(
            tracker.recordChanged(at: 2000)
                == .changeCandidate(
                    consecutiveSampleCount: 1,
                    changedDurationMilliseconds: 0,
                ),
        )
        #expect(tracker.recordChanged(at: 2100) == .changeConfirmed)
    }

    @Test func `nonmonotonic sample resets confirmation history`() throws {
        var tracker = try PageChangeConfirmationTracker(
            minimumConsecutiveChangedSamples: 2,
            minimumChangedDurationMilliseconds: 100,
        )

        _ = tracker.recordChanged(at: 1000)
        #expect(
            tracker.recordChanged(at: 1000)
                == .indeterminate(.nonMonotonicTimestamp),
        )
        #expect(
            tracker.recordChanged(at: 1100)
                == .changeCandidate(
                    consecutiveSampleCount: 1,
                    changedDurationMilliseconds: 0,
                ),
        )
    }

    @Test func `post capture gate opens at exactly one second`() {
        var gate = PostCaptureDelayGate(
            parameters: .provisional(),
        )

        #expect(gate.admitsEvaluation(at: 4999))
        gate.recordCaptureSuccess(at: 5000)
        #expect(!gate.admitsEvaluation(at: 4999))
        #expect(!gate.admitsEvaluation(at: 5000))
        #expect(!gate.admitsEvaluation(at: 5999))
        #expect(gate.admitsEvaluation(at: 6000))
        #expect(gate.admitsEvaluation(at: 6001))
    }

    @Test func `each capture restarts the independent delay gate`() {
        var gate = PostCaptureDelayGate(
            parameters: .provisional(),
        )
        gate.recordCaptureSuccess(at: 5000)
        #expect(gate.admitsEvaluation(at: 6000))

        gate.recordCaptureSuccess(at: 6000)
        #expect(!gate.admitsEvaluation(at: 6999))
        #expect(gate.admitsEvaluation(at: 7000))

        gate.reset()
        #expect(gate.admitsEvaluation(at: 0))
    }

    private func parameters(
        normalizedImageDimension: Int = 64,
        centralRegionInsetRatio: Double = 0.15,
    ) throws -> PageChangeDetectionParameters {
        try PageChangeDetectionParameters(
            profileID: "paperbook.page-change.test.v1",
            normalizedImageDimension: normalizedImageDimension,
            centralRegionInsetRatio: centralRegionInsetRatio,
            minimumReferenceLuminanceDifference: 0.08,
            minimumReferencePerceptualHashDistance: 0.18,
            maximumCandidateLuminanceDifference: 0.04,
            maximumCandidatePerceptualHashDistance: 0.1,
            minimumConsecutiveChangedSamples: 3,
            minimumChangedDurationMilliseconds: 500,
        )
    }
}
