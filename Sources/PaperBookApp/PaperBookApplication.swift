import PaperBook
import SwiftUI

@main
struct PaperBookApplication: App {
    @StateObject private var viewModel = LibraryViewModel()

    var body: some Scene {
        WindowGroup {
            LibraryStatusView(viewModel: viewModel)
                .task {
                    await viewModel.start()
                }
        }
        .defaultSize(width: 560, height: 420)
    }
}

private struct LibraryStatusView: View {
    @ObservedObject var viewModel: LibraryViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("PaperBook")
                .font(.largeTitle)
                .fontWeight(.semibold)

            switch viewModel.state {
            case .idle, .loading:
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Opening the local library…")
                }
            case let .ready(snapshot):
                readyContent(snapshot)
            case let .recoveryRequired(snapshot):
                recoveryContent(snapshot)
            case let .failed(message):
                failedContent(message)
            }

            Spacer()
        }
        .padding(32)
        .frame(minWidth: 480, minHeight: 320)
    }

    @ViewBuilder
    private func readyContent(_ snapshot: LibraryStartupSnapshot) -> some View {
        Label("Local library ready", systemImage: "checkmark.circle.fill")
            .foregroundStyle(.green)

        libraryDetails(snapshot)
    }

    @ViewBuilder
    private func recoveryContent(_ snapshot: LibraryStartupSnapshot) -> some View {
        Label("Local library needs recovery", systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(.orange)

        Text("Pending files were preserved and were not marked as completed.")
            .foregroundStyle(.secondary)

        libraryDetails(snapshot)

        ForEach(snapshot.recoveryReport.issues) { issue in
            VStack(alignment: .leading, spacing: 4) {
                Text(issue.code.rawValue)
                    .font(.headline)
                Text(issue.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
    }

    @ViewBuilder
    private func libraryDetails(_ snapshot: LibraryStartupSnapshot) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 32, verticalSpacing: 10) {
            summaryRow("Sessions", value: snapshot.summary.sessionCount)
            summaryRow("Pages", value: snapshot.summary.pageCount)
            summaryRow("Artifacts", value: snapshot.summary.artifactCount)
            summaryRow("Pending commits", value: snapshot.summary.pendingCommitCount)
            summaryRow(
                "Recovered at startup",
                value: snapshot.recoveryReport.recoveredCommitCount,
            )
            summaryRow(
                "Quarantined at startup",
                value: snapshot.recoveryReport.quarantinedFiles.count,
            )
            summaryRow("Recovery issues", value: snapshot.recoveryReport.issues.count)
        }

        ForEach(snapshot.recoveryReport.quarantinedFiles) { file in
            VStack(alignment: .leading, spacing: 4) {
                Text("Quarantined untracked file")
                    .font(.headline)
                Text("\(file.sourceRelativePath) → \(file.recoveryRelativePath)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }

        Text(snapshot.rootURL.path(percentEncoded: false))
            .font(.caption)
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
    }

    @ViewBuilder
    private func failedContent(_ message: String) -> some View {
        Label("The local library could not be opened", systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(.red)

        Text(message)
            .foregroundStyle(.secondary)
            .textSelection(.enabled)

        Button("Retry") {
            Task {
                await viewModel.retry()
            }
        }
    }

    private func summaryRow(_ label: String, value: Int) -> some View {
        GridRow {
            Text(label)
                .foregroundStyle(.secondary)
            Text(value, format: .number)
                .monospacedDigit()
        }
    }
}
