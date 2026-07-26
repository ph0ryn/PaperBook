import Foundation
import PaperBook

@MainActor
final class LibraryViewModel: ObservableObject {
    enum State {
        case idle
        case loading
        case ready(LibraryStartupSnapshot)
        case recoveryRequired(LibraryStartupSnapshot)
        case failed(String)
    }

    @Published private(set) var state: State = .idle

    private let runtime = LibraryRuntime()

    func start() async {
        guard case .idle = state else {
            return
        }

        state = .loading

        do {
            let snapshot = try await runtime.start()
            if snapshot.recoveryReport.issues.isEmpty {
                state = .ready(snapshot)
            } else {
                state = .recoveryRequired(snapshot)
            }
        } catch {
            if let description = (error as? LocalizedError)?.errorDescription {
                state = .failed(description)
            } else {
                state = .failed(String(describing: error))
            }
        }
    }

    func retry() async {
        state = .idle
        await start()
    }
}
