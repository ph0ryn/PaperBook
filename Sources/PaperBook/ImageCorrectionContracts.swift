import Foundation

public struct DocumentCorrectionParameters: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let jpegQuality: Double
    public let minimumVisionConfidence: Double

    public init(
        jpegQuality: Double = 0.92,
        minimumVisionConfidence: Double = 0,
    ) throws {
        guard jpegQuality > 0, jpegQuality <= 1 else {
            throw DocumentCorrectionContractError.invalidJPEGQuality
        }
        guard minimumVisionConfidence >= 0, minimumVisionConfidence <= 1 else {
            throw DocumentCorrectionContractError.invalidVisionConfidence
        }
        schemaVersion = Self.currentSchemaVersion
        self.jpegQuality = jpegQuality
        self.minimumVisionConfidence = minimumVisionConfidence
    }
}

public enum DocumentCorrectionContractError: Error, Equatable, Sendable {
    case invalidJPEGQuality
    case invalidVisionConfidence
}

public struct CorrectedImageOutput: Sendable {
    public let encodedJPEG: Data
    public let quadrilateral: NormalizedQuadrilateral
    public let visionConfidence: Double
    public let qualityState: ArtifactQualityState

    public init(
        encodedJPEG: Data,
        quadrilateral: NormalizedQuadrilateral,
        visionConfidence: Double,
        qualityState: ArtifactQualityState,
    ) {
        self.encodedJPEG = encodedJPEG
        self.quadrilateral = quadrilateral
        self.visionConfidence = visionConfidence
        self.qualityState = qualityState
    }
}
