import Foundation

public struct PaperBookLibraryPaths: Equatable, Sendable {
    public let rootURL: URL

    public init(rootURL: URL) {
        self.rootURL = rootURL.standardizedFileURL
    }

    public static func applicationSupport() throws -> PaperBookLibraryPaths {
        let applicationSupportURL = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true,
        )

        return PaperBookLibraryPaths(
            rootURL: applicationSupportURL.appending(path: "PaperBook", directoryHint: .isDirectory),
        )
    }

    public var databaseURL: URL {
        rootURL.appending(path: "Library.sqlite", directoryHint: .notDirectory)
    }

    public var stagingURL: URL {
        rootURL.appending(path: "Staging", directoryHint: .isDirectory)
    }

    public var recoveryURL: URL {
        rootURL.appending(path: "Recovery", directoryHint: .isDirectory)
    }

    public var originalArtifactsURL: URL {
        rootURL.appending(
            path: "Artifacts/Originals",
            directoryHint: .isDirectory,
        )
    }

    public func prepareDirectories() throws {
        for directoryURL in requiredDirectoryURLs {
            try FileManager.default.createDirectory(
                at: directoryURL,
                withIntermediateDirectories: true,
            )
        }
    }

    func url(forRelativePath relativePath: String) throws -> URL {
        guard
            !relativePath.isEmpty,
            !relativePath.hasPrefix("/"),
            !relativePath.split(separator: "/", omittingEmptySubsequences: false).contains(".."),
            !relativePath.split(separator: "/", omittingEmptySubsequences: false).contains("."),
            !relativePath.split(separator: "/", omittingEmptySubsequences: false).contains("")
        else {
            throw PaperBookPersistenceError.invalidRelativePath(relativePath)
        }

        let candidateURL = rootURL.appending(path: relativePath).standardizedFileURL
        let rootPath = rootURL.path(percentEncoded: false)
        let rootPrefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"

        guard candidateURL.path(percentEncoded: false).hasPrefix(rootPrefix) else {
            throw PaperBookPersistenceError.invalidRelativePath(relativePath)
        }

        return candidateURL
    }

    func relativePath(for url: URL) throws -> String {
        let candidateURL = url.standardizedFileURL
        let rootPath = rootURL.path(percentEncoded: false)
        let rootPrefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        let candidatePath = candidateURL.path(percentEncoded: false)

        guard candidatePath.hasPrefix(rootPrefix) else {
            throw PaperBookPersistenceError.invalidRelativePath(candidatePath)
        }

        return String(candidatePath.dropFirst(rootPrefix.count))
    }

    var reconciliationScanDirectoryURLs: [URL] {
        [stagingURL] + artifactDirectoryURLs
    }

    private var artifactDirectoryURLs: [URL] {
        let artifactDirectoryNames = [
            "Originals",
            "Detection",
            "Masks",
            "Geometry",
            "Corrected",
            "OCR",
            "Markdown",
        ]
        let artifactsURL = rootURL.appending(path: "Artifacts", directoryHint: .isDirectory)

        return artifactDirectoryNames.map {
            artifactsURL.appending(path: $0, directoryHint: .isDirectory)
        }
    }

    private var requiredDirectoryURLs: [URL] {
        [
            rootURL,
            stagingURL,
            recoveryURL,
        ] + artifactDirectoryURLs
    }
}
