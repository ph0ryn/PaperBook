import PaperBook
@testable import PaperBookVision
import Testing

struct QuadrilateralMetricsTests {
    @Test func `identical quadrilaterals have complete overlap`() throws {
        let quadrilateral = try rectangle(
            minimumX: 0.1,
            minimumY: 0.2,
            maximumX: 0.9,
            maximumY: 0.8,
        )

        let metrics = try #require(
            QuadrilateralMetrics.compare(
                previous: quadrilateral,
                current: quadrilateral,
            ),
        )

        #expect(abs(metrics.cornerMotion) < 0.000_001)
        #expect(abs(metrics.areaChangeRatio) < 0.000_001)
        #expect(abs(metrics.intersectionOverUnion - 1) < 0.000_001)
        #expect(abs(QuadrilateralMetrics.area(of: quadrilateral) - 0.48) < 0.000_001)
    }

    @Test func `moving a document changes motion and overlap`() throws {
        let previous = try rectangle(
            minimumX: 0.1,
            minimumY: 0.2,
            maximumX: 0.7,
            maximumY: 0.8,
        )
        let current = try rectangle(
            minimumX: 0.3,
            minimumY: 0.2,
            maximumX: 0.9,
            maximumY: 0.8,
        )

        let metrics = try #require(
            QuadrilateralMetrics.compare(
                previous: previous,
                current: current,
            ),
        )

        #expect(metrics.cornerMotion > 0.1)
        #expect(metrics.areaChangeRatio < 0.000_001)
        #expect(metrics.intersectionOverUnion > 0.4)
        #expect(metrics.intersectionOverUnion < 0.6)
    }

    private func rectangle(
        minimumX: Double,
        minimumY: Double,
        maximumX: Double,
        maximumY: Double,
    ) throws -> NormalizedQuadrilateral {
        try NormalizedQuadrilateral(
            topLeft: NormalizedPoint(x: minimumX, y: maximumY),
            topRight: NormalizedPoint(x: maximumX, y: maximumY),
            bottomRight: NormalizedPoint(x: maximumX, y: minimumY),
            bottomLeft: NormalizedPoint(x: minimumX, y: minimumY),
        )
    }
}
