import Darwin
import Foundation
import PaperBook

struct ArtifactFileStore {
    typealias WriteImplementation = @Sendable (Data, URL) throws -> Void

    let paths: PaperBookLibraryPaths
    private let writeImplementation: WriteImplementation

    init(paths: PaperBookLibraryPaths) {
        self.paths = paths
        writeImplementation = Self.durablyWriteNewFile
    }

    init(
        paths: PaperBookLibraryPaths,
        writeImplementation: @escaping WriteImplementation,
    ) {
        self.paths = paths
        self.writeImplementation = writeImplementation
    }

    func url(forRelativePath relativePath: String) throws -> URL {
        try paths.url(forRelativePath: relativePath)
    }

    func writeNewFile(_ data: Data, to url: URL) throws {
        try writeImplementation(data, url)
    }

    private static func durablyWriteNewFile(_ data: Data, to url: URL) throws {
        let descriptor = Darwin.open(
            url.path,
            O_WRONLY | O_CREAT | O_EXCL,
            S_IRUSR | S_IWUSR,
        )

        guard descriptor >= 0 else {
            if errno == EEXIST {
                throw PaperBookPersistenceError.fileAlreadyExists(url.path)
            }
            throw PaperBookPersistenceError.storageFailure(
                Self.posixErrorDescription(path: url.path),
            )
        }

        let fileHandle = FileHandle(
            fileDescriptor: descriptor,
            closeOnDealloc: true,
        )

        do {
            try fileHandle.write(contentsOf: data)
            try fileHandle.synchronize()
            try fileHandle.close()
        } catch {
            try? fileHandle.close()
            throw PaperBookPersistenceError.storageFailure(
                "Could not durably write \(url.lastPathComponent): \(error)",
            )
        }
    }

    func publish(stagingURL: URL, finalURL: URL) throws {
        let result: Int32 = stagingURL.withUnsafeFileSystemRepresentation { stagingPath in
            finalURL.withUnsafeFileSystemRepresentation { finalPath in
                guard let stagingPath, let finalPath else {
                    return Int32(-1)
                }
                return renameatx_np(
                    AT_FDCWD,
                    stagingPath,
                    AT_FDCWD,
                    finalPath,
                    UInt32(RENAME_EXCL),
                )
            }
        }

        guard result == 0 else {
            let errorNumber = errno
            if errorNumber == EEXIST {
                throw PaperBookPersistenceError.fileAlreadyExists(finalURL.path)
            }
            throw PaperBookPersistenceError.storageFailure(
                "Could not publish \(finalURL.lastPathComponent): "
                    + "[\(errorNumber)] \(String(cString: strerror(errorNumber)))",
            )
        }
    }

    func verifyFile(
        at url: URL,
        against commit: PendingOriginalCommit,
    ) throws {
        try verifyFile(
            at: url,
            byteCount: commit.byteCount,
            sha256: commit.sha256,
        )
    }

    func verifyFile(
        at url: URL,
        against commit: PendingDerivedCommit,
    ) throws {
        try verifyFile(
            at: url,
            byteCount: commit.byteCount,
            sha256: commit.sha256,
        )
    }

    private func verifyFile(
        at url: URL,
        byteCount: Int64,
        sha256: String,
    ) throws {
        let fingerprint = try ArtifactFileVerifier.fingerprint(at: url)

        guard
            fingerprint.byteCount == byteCount,
            fingerprint.sha256 == sha256
        else {
            throw PaperBookPersistenceError.fileVerificationFailed(
                "\(url.lastPathComponent) expected \(byteCount) bytes and "
                    + "\(sha256), got \(fingerprint.byteCount) bytes and "
                    + fingerprint.sha256,
            )
        }
    }

    func fileMatchesCommit(
        at url: URL,
        commit: PendingOriginalCommit,
    ) -> Bool {
        fileMatchesCommit(
            at: url,
            byteCount: commit.byteCount,
            sha256: commit.sha256,
        )
    }

    func fileMatchesCommit(
        at url: URL,
        commit: PendingDerivedCommit,
    ) -> Bool {
        fileMatchesCommit(
            at: url,
            byteCount: commit.byteCount,
            sha256: commit.sha256,
        )
    }

    func fileMatchesCommit(
        at url: URL,
        byteCount: Int64,
        sha256: String,
    ) -> Bool {
        guard let fingerprint = try? ArtifactFileVerifier.fingerprint(at: url) else {
            return false
        }

        return fingerprint.byteCount == byteCount
            && fingerprint.sha256 == sha256
    }

    @discardableResult
    func quarantineFile(
        at sourceURL: URL,
        artifactID: ArtifactID,
        label: String,
    ) throws -> QuarantinedFile {
        let sourceRelativePath = try paths.relativePath(for: sourceURL)
        let recoveryURL = paths.recoveryURL.appending(
            path: "\(artifactID)-\(label)-\(UUID().uuidString.lowercased())",
            directoryHint: .notDirectory,
        )

        try moveToRecovery(sourceURL: sourceURL, recoveryURL: recoveryURL)
        return try QuarantinedFile(
            sourceRelativePath: sourceRelativePath,
            recoveryRelativePath: paths.relativePath(for: recoveryURL),
        )
    }

    func quarantineUntrackedFiles(
        referencedRelativePaths: Set<String>,
    ) throws -> [QuarantinedFile] {
        var candidates: [(url: URL, relativePath: String)] = []

        for directoryURL in paths.reconciliationScanDirectoryURLs {
            let entries = try FileManager.default.contentsOfDirectory(
                at: directoryURL,
                includingPropertiesForKeys: [
                    .isDirectoryKey,
                    .isSymbolicLinkKey,
                ],
            )

            for entryURL in entries {
                let values = try entryURL.resourceValues(
                    forKeys: [
                        .isDirectoryKey,
                        .isSymbolicLinkKey,
                    ],
                )
                guard values.isDirectory != true || values.isSymbolicLink == true else {
                    continue
                }

                let relativePath = try paths.relativePath(for: entryURL)
                guard !referencedRelativePaths.contains(relativePath) else {
                    continue
                }
                candidates.append((entryURL, relativePath))
            }
        }

        return try candidates
            .sorted { $0.relativePath < $1.relativePath }
            .map { candidate in
                let recoveryURL = paths.recoveryURL.appending(
                    path: "untracked-\(UUID().uuidString.lowercased())",
                    directoryHint: .notDirectory,
                )
                try moveToRecovery(
                    sourceURL: candidate.url,
                    recoveryURL: recoveryURL,
                )
                let recoveryRelativePath = try paths.relativePath(for: recoveryURL)
                return QuarantinedFile(
                    sourceRelativePath: candidate.relativePath,
                    recoveryRelativePath: recoveryRelativePath,
                )
            }
    }

    private func moveToRecovery(sourceURL: URL, recoveryURL: URL) throws {
        do {
            try FileManager.default.moveItem(at: sourceURL, to: recoveryURL)
        } catch {
            throw PaperBookPersistenceError.storageFailure(
                "Could not move \(sourceURL.lastPathComponent) to Recovery: \(error)",
            )
        }
    }

    func verificationIssue(for artifact: ArtifactMetadata) -> RecoveryIssue? {
        guard let artifactURL = try? url(forRelativePath: artifact.relativePath) else {
            return RecoveryIssue(
                artifactID: artifact.id,
                code: .committedArtifactMismatch,
                detail: "The committed artifact has an invalid relative path.",
            )
        }

        guard FileManager.default.fileExists(atPath: artifactURL.path) else {
            return RecoveryIssue(
                artifactID: artifact.id,
                code: .committedArtifactMissing,
                detail: "The committed artifact file is missing.",
            )
        }

        guard
            let fingerprint = try? ArtifactFileVerifier.fingerprint(at: artifactURL),
            fingerprint.byteCount == artifact.byteCount,
            fingerprint.sha256 == artifact.sha256
        else {
            return RecoveryIssue(
                artifactID: artifact.id,
                code: .committedArtifactMismatch,
                detail: "The committed artifact does not match its recorded hash and size.",
            )
        }

        return nil
    }

    private static func posixErrorDescription(path: String) -> String {
        let errorNumber = errno
        let message = String(cString: strerror(errorNumber))
        return "Could not create \(path): [\(errorNumber)] \(message)"
    }
}
