import PaperBook
import SwiftUI

struct LibrarySidebar: View {
    @ObservedObject var viewModel: LibraryViewModel
    let retry: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("PaperBook")
                    .font(.largeTitle)
                    .fontWeight(.semibold)

                libraryContent

                Spacer(minLength: 0)
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    @ViewBuilder
    private var libraryContent: some View {
        switch viewModel.state {
        case .idle, .loading:
            Label("Opening local library", systemImage: "externaldrive.fill")
                .foregroundStyle(.secondary)
        case let .ready(snapshot):
            Label("Local library ready", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)

            libraryDetails(snapshot)
        case let .recoveryRequired(snapshot):
            Label("Library needs recovery", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)

            Text("Pending files were preserved and were not marked as completed.")
                .font(.callout)
                .foregroundStyle(.secondary)

            libraryDetails(snapshot)

            ForEach(snapshot.recoveryReport.issues) { issue in
                detailBlock(title: issue.code.rawValue, detail: issue.detail)
            }
        case let .failed(message):
            Label("Library could not be opened", systemImage: "xmark.octagon.fill")
                .foregroundStyle(.red)

            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)

            Button("Retry library", action: retry)
                .buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    private func libraryDetails(_ snapshot: LibraryStartupSnapshot) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 8) {
            summaryRow("Sessions", value: snapshot.summary.sessionCount)
            summaryRow("Pages", value: snapshot.summary.pageCount)
            summaryRow("Artifacts", value: snapshot.summary.artifactCount)
            summaryRow("Pending", value: snapshot.summary.pendingCommitCount)
            summaryRow("Recovered", value: snapshot.recoveryReport.recoveredCommitCount)
            summaryRow("Quarantined", value: snapshot.recoveryReport.quarantinedFiles.count)
            summaryRow("Issues", value: snapshot.recoveryReport.issues.count)
        }

        ForEach(snapshot.recoveryReport.quarantinedFiles) { file in
            detailBlock(
                title: "Quarantined untracked file",
                detail: "\(file.sourceRelativePath) → \(file.recoveryRelativePath)",
            )
        }

        Divider()

        Text(snapshot.rootURL.path(percentEncoded: false))
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .textSelection(.enabled)
    }

    private func summaryRow(_ label: String, value: Int) -> some View {
        GridRow {
            Text(label)
                .foregroundStyle(.secondary)
            Text(value, format: .number)
                .monospacedDigit()
        }
    }

    private func detailBlock(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.headline)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }
}
