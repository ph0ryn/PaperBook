import CoreGraphics
import PaperBook
import PaperBookVision
import Testing

// Synthetic document fixtures intentionally live beside their behavioral assertions.
// swiftlint:disable file_length
// swiftlint:disable:next type_body_length
struct PageChangeDetectorTests {
    @Test func `evaluation is indeterminate until a reference is set`() async throws {
        let detector = try PageChangeDetector(parameters: testParameters())
        let fixture = try documentFixture(.horizontalLines)

        let result = try await detector.evaluate(
            fixture.image,
            quadrilateral: fixture.quadrilateral,
            observedAtMilliseconds: 1000,
        )

        #expect(result.state == .indeterminate(.referenceNotSet))
        #expect(result.metrics == nil)
    }

    @Test func `clearing a reference makes evaluation indeterminate`() async throws {
        let detector = try PageChangeDetector(parameters: testParameters())
        let fixture = try documentFixture(.horizontalLines)
        try await detector.setReference(
            fixture.image,
            quadrilateral: fixture.quadrilateral,
        )

        await detector.clearReference()
        let result = try await detector.evaluate(
            fixture.image,
            quadrilateral: fixture.quadrilateral,
            observedAtMilliseconds: 1000,
        )

        #expect(result.state == .indeterminate(.referenceNotSet))
    }

    @Test func `the same page never confirms a change`() async throws {
        let detector = try PageChangeDetector(parameters: testParameters())
        let reference = try documentFixture(.horizontalLines)
        try await detector.setReference(
            reference.image,
            quadrilateral: reference.quadrilateral,
        )

        for index in 0 ..< 60 {
            let result = try await detector.evaluate(
                reference.image,
                quadrilateral: reference.quadrilateral,
                observedAtMilliseconds: UInt64(1000 + (index * 100)),
            )
            #expect(result.state == .samePage)
        }
    }

    @Test func `rectified page jitter remains the same page`() async throws {
        let detector = try PageChangeDetector(parameters: testParameters())
        let reference = try documentFixture(.horizontalLines)
        try await detector.setReference(
            reference.image,
            quadrilateral: reference.quadrilateral,
        )

        for offset in [-6, -3, 2, 5] {
            let fixture = try documentFixture(
                .horizontalLines,
                offsetX: offset,
                offsetY: -offset,
            )
            let result = try await detector.evaluate(
                fixture.image,
                quadrilateral: fixture.quadrilateral,
                observedAtMilliseconds: UInt64(2000 + offset + 6),
            )
            #expect(result.state == .samePage)
        }
    }

    @Test func `global exposure changes remain the same page`() async throws {
        let detector = try PageChangeDetector(parameters: testParameters())
        let reference = try documentFixture(.horizontalLines)
        try await detector.setReference(
            reference.image,
            quadrilateral: reference.quadrilateral,
        )

        // swiftlint:disable opening_brace
        for (index, exposureScale) in [0.72, 0.88, 1.12, 1.25]
            .enumerated()
        {
            let fixture = try documentFixture(
                .horizontalLines,
                exposureScale: exposureScale,
            )
            let result = try await detector.evaluate(
                fixture.image,
                quadrilateral: fixture.quadrilateral,
                observedAtMilliseconds: UInt64(3000 + (index * 100)),
            )
            #expect(result.state == .samePage)
        }
        // swiftlint:enable opening_brace
    }

    @Test func `a temporary obstruction cannot confirm a change`() async throws {
        let detector = try PageChangeDetector(parameters: testParameters())
        let reference = try documentFixture(.horizontalLines)
        try await detector.setReference(
            reference.image,
            quadrilateral: reference.quadrilateral,
        )
        let obstruction = try documentFixture(
            .horizontalLines,
            hasCentralObstruction: true,
        )

        let obstructed = try await detector.evaluate(
            obstruction.image,
            quadrilateral: obstruction.quadrilateral,
            observedAtMilliseconds: 4000,
        )
        #expect(obstructed.state != .changeConfirmed)

        let restored = try await detector.evaluate(
            reference.image,
            quadrilateral: reference.quadrilateral,
            observedAtMilliseconds: 4500,
        )
        #expect(restored.state == .samePage)

        let nextObstruction = try await detector.evaluate(
            obstruction.image,
            quadrilateral: obstruction.quadrilateral,
            observedAtMilliseconds: 5000,
        )
        #expect(nextObstruction.state != .changeConfirmed)
    }

    // swiftlint:disable:next function_body_length
    @Test func `a consistent different page confirms at both boundaries`() async throws {
        let parameters = try testParameters()
        let detector = PageChangeDetector(parameters: parameters)
        let reference = try documentFixture(.horizontalLines)
        let changedPage = try documentFixture(.verticalColumns)
        try await detector.setReference(
            reference.image,
            quadrilateral: reference.quadrilateral,
        )

        let seed = try await detector.evaluate(
            changedPage.image,
            quadrilateral: changedPage.quadrilateral,
            observedAtMilliseconds: 6000,
        )
        #expect(
            seed.state
                == .changeCandidate(
                    consecutiveSampleCount: 0,
                    changedDurationMilliseconds: 0,
                ),
        )

        let firstConsistent = try await detector.evaluate(
            changedPage.image,
            quadrilateral: changedPage.quadrilateral,
            observedAtMilliseconds: 6100,
        )
        #expect(
            firstConsistent.state
                == .changeCandidate(
                    consecutiveSampleCount: 1,
                    changedDurationMilliseconds: 0,
                ),
        )

        let countBoundaryOnly = try await detector.evaluate(
            changedPage.image,
            quadrilateral: changedPage.quadrilateral,
            observedAtMilliseconds: 6199,
        )
        #expect(
            countBoundaryOnly.state
                == .changeCandidate(
                    consecutiveSampleCount: 2,
                    changedDurationMilliseconds: 99,
                ),
        )

        let confirmed = try await detector.evaluate(
            changedPage.image,
            quadrilateral: changedPage.quadrilateral,
            observedAtMilliseconds: 6200,
        )
        #expect(confirmed.state == .changeConfirmed)
        #expect(
            confirmed.metrics?.referenceLuminanceDifference ?? 0
                >= parameters.minimumReferenceLuminanceDifference,
        )
        #expect(
            confirmed.metrics?.referencePerceptualHashDistance ?? 0
                >= parameters.minimumReferencePerceptualHashDistance,
        )
    }

    @Test func `returning to an earlier page confirms after reference replacement`() async throws {
        let detector = try PageChangeDetector(parameters: testParameters())
        let pageA = try documentFixture(.horizontalLines)
        let pageB = try documentFixture(.verticalColumns)
        try await detector.setReference(
            pageA.image,
            quadrilateral: pageA.quadrilateral,
        )

        _ = try await detector.evaluate(
            pageB.image,
            quadrilateral: pageB.quadrilateral,
            observedAtMilliseconds: 10000,
        )
        _ = try await detector.evaluate(
            pageB.image,
            quadrilateral: pageB.quadrilateral,
            observedAtMilliseconds: 10100,
        )
        let firstChange = try await detector.evaluate(
            pageB.image,
            quadrilateral: pageB.quadrilateral,
            observedAtMilliseconds: 10200,
        )
        #expect(firstChange.state == .changeConfirmed)

        try await detector.setReference(
            pageB.image,
            quadrilateral: pageB.quadrilateral,
        )
        _ = try await detector.evaluate(
            pageA.image,
            quadrilateral: pageA.quadrilateral,
            observedAtMilliseconds: 11000,
        )
        _ = try await detector.evaluate(
            pageA.image,
            quadrilateral: pageA.quadrilateral,
            observedAtMilliseconds: 11100,
        )
        let returnChange = try await detector.evaluate(
            pageA.image,
            quadrilateral: pageA.quadrilateral,
            observedAtMilliseconds: 11200,
        )

        #expect(returnChange.state == .changeConfirmed)
    }

    @Test func `inconsistent changed candidates reset confirmation`() async throws {
        let detector = try PageChangeDetector(parameters: testParameters())
        let reference = try documentFixture(.horizontalLines)
        let changedPage = try documentFixture(.verticalColumns)
        let inconsistentPage = try documentFixture(.checkerboard)
        try await detector.setReference(
            reference.image,
            quadrilateral: reference.quadrilateral,
        )

        _ = try await detector.evaluate(
            changedPage.image,
            quadrilateral: changedPage.quadrilateral,
            observedAtMilliseconds: 7000,
        )
        let inconsistent = try await detector.evaluate(
            inconsistentPage.image,
            quadrilateral: inconsistentPage.quadrilateral,
            observedAtMilliseconds: 7100,
        )
        #expect(
            inconsistent.state
                == .indeterminate(.candidateUnstable),
        )

        let newSeed = try await detector.evaluate(
            changedPage.image,
            quadrilateral: changedPage.quadrilateral,
            observedAtMilliseconds: 7500,
        )
        #expect(
            newSeed.state
                == .changeCandidate(
                    consecutiveSampleCount: 0,
                    changedDurationMilliseconds: 0,
                ),
        )
    }

    @Test func `explicit reset discards a partial changed sequence`() async throws {
        let detector = try PageChangeDetector(parameters: testParameters())
        let reference = try documentFixture(.horizontalLines)
        let changedPage = try documentFixture(.verticalColumns)
        try await detector.setReference(
            reference.image,
            quadrilateral: reference.quadrilateral,
        )

        _ = try await detector.evaluate(
            changedPage.image,
            quadrilateral: changedPage.quadrilateral,
            observedAtMilliseconds: 8000,
        )
        _ = try await detector.evaluate(
            changedPage.image,
            quadrilateral: changedPage.quadrilateral,
            observedAtMilliseconds: 8100,
        )
        await detector.resetChangeTracking()

        let afterReset = try await detector.evaluate(
            changedPage.image,
            quadrilateral: changedPage.quadrilateral,
            observedAtMilliseconds: 9000,
        )
        #expect(
            afterReset.state
                == .changeCandidate(
                    consecutiveSampleCount: 0,
                    changedDurationMilliseconds: 0,
                ),
        )
    }

    private func testParameters() throws -> PageChangeDetectionParameters {
        try PageChangeDetectionParameters(
            profileID: "paperbook.page-change.fixture-test.v1",
            normalizedImageDimension: 64,
            centralRegionInsetRatio: 0.15,
            minimumReferenceLuminanceDifference: 0.04,
            minimumReferencePerceptualHashDistance: 0.08,
            maximumCandidateLuminanceDifference: 0.03,
            maximumCandidatePerceptualHashDistance: 0.05,
            minimumConsecutiveChangedSamples: 2,
            minimumChangedDurationMilliseconds: 100,
        )
    }

    private func documentFixture(
        _ content: DocumentContent,
        offsetX: Int = 0,
        offsetY: Int = 0,
        exposureScale: Double = 1,
        hasCentralObstruction: Bool = false,
    ) throws -> DocumentFixture {
        let page = CGRect(
            x: 120 + offsetX,
            y: 80 + offsetY,
            width: 560,
            height: 440,
        )
        let imageWidth = 800.0
        let imageHeight = 600.0
        return try DocumentFixture(
            image: documentImage(
                content,
                offsetX: offsetX,
                offsetY: offsetY,
                exposureScale: exposureScale,
                hasCentralObstruction: hasCentralObstruction,
            ),
            quadrilateral: NormalizedQuadrilateral(
                topLeft: NormalizedPoint(
                    x: Double(page.minX) / imageWidth,
                    y: Double(page.maxY) / imageHeight,
                ),
                topRight: NormalizedPoint(
                    x: Double(page.maxX) / imageWidth,
                    y: Double(page.maxY) / imageHeight,
                ),
                bottomRight: NormalizedPoint(
                    x: Double(page.maxX) / imageWidth,
                    y: Double(page.minY) / imageHeight,
                ),
                bottomLeft: NormalizedPoint(
                    x: Double(page.minX) / imageWidth,
                    y: Double(page.minY) / imageHeight,
                ),
            ),
        )
    }

    // swiftlint:disable:next function_body_length
    private func documentImage(
        _ content: DocumentContent,
        offsetX: Int = 0,
        offsetY: Int = 0,
        exposureScale: Double = 1,
        hasCentralObstruction: Bool = false,
    ) -> CGImage {
        let width = 800
        let height = 600
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
        )!
        let page = CGRect(
            x: 120 + offsetX,
            y: 80 + offsetY,
            width: 560,
            height: 440,
        )

        context.setFillColor(gray(0.1, exposureScale: exposureScale))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(gray(0.78, exposureScale: exposureScale))
        context.fill(page)
        context.setStrokeColor(gray(0.04, exposureScale: exposureScale))
        context.setLineWidth(7)
        context.stroke(page)
        context.setStrokeColor(gray(0.12, exposureScale: exposureScale))
        context.setFillColor(gray(0.12, exposureScale: exposureScale))

        switch content {
        case .horizontalLines:
            context.setLineWidth(5)
            for row in 0 ..< 11 {
                let lineY = page.minY + 70 + CGFloat(row * 28)
                context.move(
                    to: CGPoint(x: page.minX + 70, y: lineY),
                )
                context.addLine(
                    to: CGPoint(
                        x: page.maxX - 70 - CGFloat((row % 3) * 30),
                        y: lineY,
                    ),
                )
                context.strokePath()
            }
        case .verticalColumns:
            for column in 0 ..< 8 {
                let columnX = page.minX + 85 + CGFloat(column * 55)
                let barHeight = CGFloat(180 + ((column % 3) * 55))
                context.fill(
                    CGRect(
                        x: columnX,
                        y: page.midY - (barHeight / 2),
                        width: 22,
                        height: barHeight,
                    ),
                )
            }
        case .checkerboard:
            for row in 0 ..< 6 {
                for column in 0 ..< 8 where (row + column).isMultiple(of: 2) {
                    context.fill(
                        CGRect(
                            x: page.minX + 75 + CGFloat(column * 52),
                            y: page.minY + 65 + CGFloat(row * 52),
                            width: 32,
                            height: 32,
                        ),
                    )
                }
            }
        }

        if hasCentralObstruction {
            context.setFillColor(
                CGColor(
                    red: 0.55,
                    green: 0.18,
                    blue: 0.12,
                    alpha: 1,
                ),
            )
            context.fill(
                CGRect(
                    x: page.midX - 90,
                    y: page.midY - 75,
                    width: 180,
                    height: 150,
                ),
            )
        }

        return context.makeImage()!
    }

    private func gray(
        _ value: Double,
        exposureScale: Double,
    ) -> CGColor {
        let adjustedValue = min(max(value * exposureScale, 0), 1)
        return CGColor(
            red: adjustedValue,
            green: adjustedValue,
            blue: adjustedValue,
            alpha: 1,
        )
    }
}

private enum DocumentContent {
    case horizontalLines
    case verticalColumns
    case checkerboard
}

private struct DocumentFixture {
    let image: CGImage
    let quadrilateral: NormalizedQuadrilateral
}
