import Combine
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

    private let runtime: LibraryRuntime

    init(runtime: LibraryRuntime) {
        self.runtime = runtime
    }

    var allowsCameraPreview: Bool {
        guard case .ready = state else {
            return false
        }
        return true
    }

    @discardableResult
    func start() async -> Bool {
        guard case .idle = state else {
            if case .ready = state {
                return true
            }
            return false
        }

        state = .loading

        do {
            let snapshot = try await runtime.start()
            if snapshot.recoveryReport.issues.isEmpty {
                state = .ready(snapshot)
                return true
            } else {
                state = .recoveryRequired(snapshot)
                return false
            }
        } catch {
            if let description = (error as? LocalizedError)?.errorDescription {
                state = .failed(description)
            } else {
                state = .failed(String(describing: error))
            }
            return false
        }
    }

    @discardableResult
    func retry() async -> Bool {
        state = .idle
        return await start()
    }

    func refreshSummary() async {
        guard case let .ready(snapshot) = state else {
            return
        }

        do {
            let summary = try await runtime.summary()
            state = .ready(
                LibraryStartupSnapshot(
                    rootURL: snapshot.rootURL,
                    summary: summary,
                    recoveryReport: snapshot.recoveryReport,
                ),
            )
        } catch {
            if let description = (error as? LocalizedError)?.errorDescription {
                state = .failed(description)
            } else {
                state = .failed(String(describing: error))
            }
        }
    }
}
