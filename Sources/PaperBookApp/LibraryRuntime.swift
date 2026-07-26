import PaperBook
import PaperBookPersistence

actor LibraryRuntime {
    private var repository: GRDBLibraryRepository?
    private var artifactStore: OriginalArtifactStore?

    func start() async throws -> LibraryStartupSnapshot {
        let paths = try PaperBookLibraryPaths.applicationSupport()
        let repository = try GRDBLibraryRepository(databaseURL: paths.databaseURL)
        let artifactStore = try OriginalArtifactStore(
            paths: paths,
            repository: repository,
        )
        let recoveryReport = try await artifactStore.reconcileLibrary()
        let summary = try await repository.summary()

        self.repository = repository
        self.artifactStore = artifactStore

        return LibraryStartupSnapshot(
            rootURL: paths.rootURL,
            summary: summary,
            recoveryReport: recoveryReport,
        )
    }
}
