import PaperBook

struct QuadrilateralTemporalMetrics: Equatable {
    let cornerMotion: Double
    let areaChangeRatio: Double
    let intersectionOverUnion: Double
}

enum QuadrilateralMetrics {
    static func compare(
        previous: NormalizedQuadrilateral?,
        current: NormalizedQuadrilateral,
    ) -> QuadrilateralTemporalMetrics? {
        guard let previous else {
            return nil
        }

        let previousPoints = points(of: previous)
        let currentPoints = points(of: current)
        var cornerMotion = 0.0
        for (previousPoint, currentPoint) in zip(
            previousPoints,
            currentPoints,
        ) {
            let deltaX = currentPoint.x - previousPoint.x
            let deltaY = currentPoint.y - previousPoint.y
            let normalizedDistance = (
                (deltaX * deltaX) + (deltaY * deltaY),
            ).squareRoot() / Double(2).squareRoot()
            cornerMotion = max(cornerMotion, normalizedDistance)
        }
        let previousArea = area(of: previous)
        let currentArea = area(of: current)
        let areaChangeRatio = min(
            1,
            abs(currentArea - previousArea) / max(previousArea, 0.000_001),
        )
        let intersectionArea = polygonArea(
            convexIntersection(
                subject: previousPoints,
                clip: currentPoints,
            ),
        )
        let unionArea = max(0, previousArea + currentArea - intersectionArea)
        let intersectionOverUnion = unionArea > 0
            ? min(1, intersectionArea / unionArea)
            : 0

        return QuadrilateralTemporalMetrics(
            cornerMotion: cornerMotion,
            areaChangeRatio: areaChangeRatio,
            intersectionOverUnion: intersectionOverUnion,
        )
    }

    static func area(of quadrilateral: NormalizedQuadrilateral) -> Double {
        min(1, polygonArea(points(of: quadrilateral)))
    }

    private static func points(
        of quadrilateral: NormalizedQuadrilateral,
    ) -> [NormalizedPoint] {
        [
            quadrilateral.topLeft,
            quadrilateral.topRight,
            quadrilateral.bottomRight,
            quadrilateral.bottomLeft,
        ]
    }

    private static func polygonArea(_ polygon: [NormalizedPoint]) -> Double {
        guard polygon.count >= 3 else {
            return 0
        }

        let doubledArea = polygon.indices.reduce(0.0) { area, index in
            let next = polygon[(index + 1) % polygon.count]
            return area
                + (polygon[index].x * next.y)
                - (next.x * polygon[index].y)
        }
        return abs(doubledArea) / 2
    }

    private static func signedArea(_ polygon: [NormalizedPoint]) -> Double {
        guard polygon.count >= 3 else {
            return 0
        }

        let doubledArea = polygon.indices.reduce(0.0) { area, index in
            let next = polygon[(index + 1) % polygon.count]
            return area
                + (polygon[index].x * next.y)
                - (next.x * polygon[index].y)
        }
        return doubledArea / 2
    }

    private static func convexIntersection(
        subject: [NormalizedPoint],
        clip: [NormalizedPoint],
    ) -> [NormalizedPoint] {
        guard subject.count >= 3, clip.count >= 3 else {
            return []
        }

        let orientation = signedArea(clip) >= 0 ? 1.0 : -1.0
        var output = subject

        for index in clip.indices {
            let edgeStart = clip[index]
            let edgeEnd = clip[(index + 1) % clip.count]
            let input = output
            output = []

            guard var previous = input.last else {
                break
            }

            for current in input {
                let currentInside = isInside(
                    current,
                    edgeStart: edgeStart,
                    edgeEnd: edgeEnd,
                    orientation: orientation,
                )
                let previousInside = isInside(
                    previous,
                    edgeStart: edgeStart,
                    edgeEnd: edgeEnd,
                    orientation: orientation,
                )

                if currentInside {
                    if !previousInside,
                       let intersection = lineIntersection(
                           segmentStart: previous,
                           segmentEnd: current,
                           edgeStart: edgeStart,
                           edgeEnd: edgeEnd,
                       )
                    {
                        output.append(intersection)
                    }
                    output.append(current)
                } else if previousInside,
                          let intersection = lineIntersection(
                              segmentStart: previous,
                              segmentEnd: current,
                              edgeStart: edgeStart,
                              edgeEnd: edgeEnd,
                          )
                {
                    output.append(intersection)
                }

                previous = current
            }
        }

        return output
    }

    private static func isInside(
        _ point: NormalizedPoint,
        edgeStart: NormalizedPoint,
        edgeEnd: NormalizedPoint,
        orientation: Double,
    ) -> Bool {
        let crossProduct =
            ((edgeEnd.x - edgeStart.x) * (point.y - edgeStart.y))
                - ((edgeEnd.y - edgeStart.y) * (point.x - edgeStart.x))
        return (crossProduct * orientation) >= -0.000_000_001
    }

    private static func lineIntersection(
        segmentStart: NormalizedPoint,
        segmentEnd: NormalizedPoint,
        edgeStart: NormalizedPoint,
        edgeEnd: NormalizedPoint,
    ) -> NormalizedPoint? {
        let segmentDirection = (
            x: segmentEnd.x - segmentStart.x,
            y: segmentEnd.y - segmentStart.y,
        )
        let edgeDirection = (
            x: edgeEnd.x - edgeStart.x,
            y: edgeEnd.y - edgeStart.y,
        )
        let denominator =
            (segmentDirection.x * edgeDirection.y)
                - (segmentDirection.y * edgeDirection.x)

        guard abs(denominator) > 0.000_000_001 else {
            return nil
        }

        let startDelta = (
            x: edgeStart.x - segmentStart.x,
            y: edgeStart.y - segmentStart.y,
        )
        let parameter =
            ((startDelta.x * edgeDirection.y)
                    - (startDelta.y * edgeDirection.x))
                / denominator
        let intersectionX = segmentStart.x + (parameter * segmentDirection.x)
        let intersectionY = segmentStart.y + (parameter * segmentDirection.y)

        return try? NormalizedPoint(
            x: min(1, max(0, intersectionX)),
            y: min(1, max(0, intersectionY)),
        )
    }
}
