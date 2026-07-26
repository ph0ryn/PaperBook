import Foundation
@testable import PaperBook
import Testing

@Test func `entity ID uses stable lowercase UUID encoding`() throws {
    let identifier = try ArtifactID(
        rawValue: #require(UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")),
    )

    let data = try CanonicalJSON.encode(identifier)

    #expect(
        String(data: data, encoding: .utf8)
            == "\"aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee\"",
    )
    #expect(try CanonicalJSON.decode(ArtifactID.self, from: data) == identifier)
}

@Test func `artifact metadata uses versioned deterministic JSON`() throws {
    let metadata = try ArtifactMetadata(
        id: ArtifactID(
            rawValue: #require(UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")),
        ),
        pageID: PageID(
            rawValue: #require(UUID(uuidString: "11111111-2222-3333-4444-555555555555")),
        ),
        kind: .original,
        outputRole: "original",
        relativePath: "Artifacts/Originals/example.jpg",
        sha256: String(repeating: "a", count: 64),
        byteCount: 42,
        uniformTypeIdentifier: OriginalImageFileType.jpeg.uniformTypeIdentifier,
        createdAt: Date(timeIntervalSince1970: 0.1239),
        producerJobID: nil,
        qualityState: .accepted,
    )

    let firstEncoding = try CanonicalJSON.encode(metadata)
    let secondEncoding = try CanonicalJSON.encode(metadata)
    let decoded = try CanonicalJSON.decode(ArtifactMetadata.self, from: firstEncoding)

    #expect(firstEncoding == secondEncoding)
    #expect(decoded == metadata)
    #expect(decoded.schemaVersion == ArtifactMetadata.currentSchemaVersion)
    #expect(decoded.createdAt == Date(timeIntervalSince1970: 0.123))
}

@Test func `artifact metadata rejects an unsupported schema version`() throws {
    let current = ArtifactMetadata(
        id: ArtifactID(),
        pageID: PageID(),
        kind: .original,
        outputRole: "original",
        relativePath: "Artifacts/Originals/example.jpg",
        sha256: String(repeating: "a", count: 64),
        byteCount: 42,
        uniformTypeIdentifier: OriginalImageFileType.jpeg.uniformTypeIdentifier,
        createdAt: Date(timeIntervalSince1970: 1),
        producerJobID: nil,
        qualityState: .accepted,
    )
    let currentJSON = try #require(
        JSONSerialization.jsonObject(with: CanonicalJSON.encode(current))
            as? [String: Any],
    )
    var unsupportedJSON = currentJSON
    unsupportedJSON["schemaVersion"] = ArtifactMetadata.currentSchemaVersion + 1
    let unsupportedData = try JSONSerialization.data(withJSONObject: unsupportedJSON)

    do {
        _ = try CanonicalJSON.decode(ArtifactMetadata.self, from: unsupportedData)
        Issue.record("An unsupported artifact metadata version unexpectedly decoded.")
    } catch let error as ArtifactMetadataContractError {
        #expect(
            error == .unsupportedSchemaVersion(
                ArtifactMetadata.currentSchemaVersion + 1,
            ),
        )
    }
}
