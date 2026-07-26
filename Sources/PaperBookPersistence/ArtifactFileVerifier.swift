import CryptoKit
import Foundation

enum ArtifactFileVerifier {
    static func fingerprint(at url: URL) throws -> ArtifactFileFingerprint {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let fileSize = attributes[.size] as? NSNumber else {
            throw PaperBookPersistenceError.fileVerificationFailed(
                "Could not read the byte count for \(url.lastPathComponent).",
            )
        }

        let fileHandle = try FileHandle(forReadingFrom: url)
        defer {
            try? fileHandle.close()
        }

        var hasher = SHA256()
        while let data = try fileHandle.read(upToCount: 1_048_576), !data.isEmpty {
            hasher.update(data: data)
        }

        return ArtifactFileFingerprint(
            byteCount: fileSize.int64Value,
            sha256: hexadecimalString(hasher.finalize()),
        )
    }

    static func sha256(_ data: Data) -> String {
        hexadecimalString(SHA256.hash(data: data))
    }

    private static func hexadecimalString(
        _ digest: some Sequence<UInt8>,
    ) -> String {
        let digits = Array("0123456789abcdef".utf8)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(64)

        for byte in digest {
            bytes.append(digits[Int(byte >> 4)])
            bytes.append(digits[Int(byte & 0x0F)])
        }

        return String(bytes: bytes, encoding: .utf8) ?? ""
    }
}

struct ArtifactFileFingerprint {
    let byteCount: Int64
    let sha256: String
}
