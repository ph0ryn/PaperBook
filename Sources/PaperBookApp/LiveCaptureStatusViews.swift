import PaperBook
import SwiftUI

struct AutomaticCaptureUnavailableBadge: View {
    let detail: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "externaldrive.badge.exclamationmark")
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text("Automatic capture unavailable")
                    .font(.headline)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

struct LiveCaptureStatusBadge: View {
    let status: LiveCaptureStatusDescriptor

    var body: some View {
        HStack(spacing: 10) {
            if status.showsProgress {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: status.symbol)
                    .foregroundStyle(status.accent)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(status.title)
                    .font(.headline)
                Text(status.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

struct CorrectionFailureBadge: View {
    let detail: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text("Corrected image failed")
                    .font(.headline)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

struct CaptureCompletionOverlay: View {
    let pageNumber: Int
    let pageChangeState: PageChangeEvaluationState?
    let minimumChangedSampleCount: Int
    let isPostCaptureDelayActive: Bool
    let isCorrectionInProgress: Bool
    let correctionIssueDetail: String?
    let hasCorrectedImage: Bool

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 54, weight: .semibold))
                .foregroundStyle(.green)

            Text(
                isCorrectionInProgress
                    ? "Page \(pageNumber) captured"
                    : "Page \(pageNumber) saved",
            )
            .font(.title)
            .fontWeight(.bold)

            Text(completionDetail)
                .font(.headline)

            Text(
                "Turn the page. Automatic capture stays locked until "
                    + "PaperBook confirms that the page content has changed.",
            )
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 430)

            HStack(spacing: 8) {
                if isCheckingNewPage {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }

                Text(pageChangeDetail)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 34)
        .padding(.vertical, 28)
        .background(
            .ultraThickMaterial,
            in: RoundedRectangle(cornerRadius: 20),
        )
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .stroke(.green.opacity(0.45), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "Page \(pageNumber) saved. Turn the page. "
                + "Automatic capture is waiting for different content.",
        )
    }

    private var isCheckingNewPage: Bool {
        if isCorrectionInProgress {
            return true
        }
        if isPostCaptureDelayActive {
            return true
        }
        if case .changeCandidate = pageChangeState {
            return true
        }
        return false
    }

    private var pageChangeDetail: String {
        if isCorrectionInProgress {
            return "Correcting and saving the page image"
        }
        if isPostCaptureDelayActive {
            return "Saved — waiting 1 second before checking the next page"
        }
        if
            case let .changeCandidate(consecutiveSampleCount, _) =
            pageChangeState
        {
            return "New page detected — checking "
                + "\(consecutiveSampleCount)/\(minimumChangedSampleCount)"
        }
        return "Waiting for a different page"
    }

    private var completionDetail: String {
        if isCorrectionInProgress {
            return "The original photo is safe. Creating the corrected image…"
        }
        if let correctionIssueDetail {
            return correctionIssueDetail
        }
        if hasCorrectedImage {
            return "The original and corrected images are safely stored."
        }
        return "The original photo is safely stored."
    }
}

struct LiveCaptureStatusDescriptor {
    let title: String
    let detail: String
    let symbol: String
    let accent: Color
    let showsProgress: Bool

    init(
        captureState: LiveCaptureWorkflowState,
        analysisResult: LiveCaptureAnalysisResult?,
        qualifyingSampleCount: Int,
        minimumQualifyingSampleCount: Int,
        recognitionIssueDetail: String?,
        storageFailureDetail: String?,
    ) {
        if let recognitionIssueDetail, Self.isAnalysisState(captureState) {
            self = LiveCaptureStatusDescriptor(
                title: "Recognition retrying",
                detail: recognitionIssueDetail,
                symbol: "viewfinder.trianglebadge.exclamationmark",
                accent: .orange,
            )
            return
        }

        self = Self.descriptor(
            for: captureState,
            analysisResult: analysisResult,
            qualifyingSampleCount: qualifyingSampleCount,
            minimumQualifyingSampleCount: minimumQualifyingSampleCount,
            storageFailureDetail: storageFailureDetail,
        )
    }

    private static func isAnalysisState(
        _ state: LiveCaptureWorkflowState,
    ) -> Bool {
        switch state {
        case .stopped, .searching, .adjusting, .stabilizing:
            true
        case .captureRequested, .captureFailed, .savingOriginal,
             .waitingForChange, .storagePaused, .paused:
            false
        }
    }

    private static func descriptor(
        for state: LiveCaptureWorkflowState,
        analysisResult: LiveCaptureAnalysisResult?,
        qualifyingSampleCount: Int,
        minimumQualifyingSampleCount: Int,
        storageFailureDetail: String?,
    ) -> LiveCaptureStatusDescriptor {
        switch state {
        case .stopped, .searching, .adjusting, .stabilizing:
            analysisDescriptor(
                for: state,
                analysisResult: analysisResult,
                qualifyingSampleCount: qualifyingSampleCount,
                minimumQualifyingSampleCount:
                minimumQualifyingSampleCount,
            )
        case .captureRequested, .captureFailed, .savingOriginal,
             .waitingForChange, .storagePaused, .paused:
            operationDescriptor(
                for: state,
                storageFailureDetail: storageFailureDetail,
            )
        }
    }

    private static func analysisDescriptor(
        for state: LiveCaptureWorkflowState,
        analysisResult: LiveCaptureAnalysisResult?,
        qualifyingSampleCount: Int,
        minimumQualifyingSampleCount: Int,
    ) -> LiveCaptureStatusDescriptor {
        switch state {
        case .stopped:
            LiveCaptureStatusDescriptor(
                title: "Automatic capture is preparing",
                detail: "Recognition starts after the camera is live.",
                symbol: "viewfinder",
                accent: .secondary,
            )
        case .searching:
            LiveCaptureStatusDescriptor(
                title: "Looking for a document",
                detail: "Place one printed page fully inside the camera view.",
                symbol: "viewfinder",
                accent: .blue,
                showsProgress: true,
            )
        case .adjusting:
            adjustingDescriptor(for: analysisResult)
        case .stabilizing:
            LiveCaptureStatusDescriptor(
                title: "Hold the document still",
                detail: "Stable samples: \(qualifyingSampleCount)"
                    + "/\(minimumQualifyingSampleCount). "
                    + "PaperBook also checks the required stable duration.",
                symbol: "hand.raised.fill",
                accent: .blue,
                showsProgress: true,
            )
        case .captureRequested, .captureFailed, .savingOriginal,
             .waitingForChange, .storagePaused, .paused:
            preconditionFailure("Expected an analysis workflow state.")
        }
    }

    private static func operationDescriptor(
        for state: LiveCaptureWorkflowState,
        storageFailureDetail: String?,
    ) -> LiveCaptureStatusDescriptor {
        switch state {
        case .captureRequested:
            LiveCaptureStatusDescriptor(
                title: "Taking photo",
                detail: "Automatic recognition passed. Keep the page still.",
                symbol: "camera.fill",
                accent: .blue,
                showsProgress: true,
            )
        case let .captureFailed(detail):
            LiveCaptureStatusDescriptor(
                title: "Automatic photo failed",
                detail: detail,
                symbol: "exclamationmark.camera.fill",
                accent: .red,
            )
        case .savingOriginal:
            LiveCaptureStatusDescriptor(
                title: "Saving original",
                detail: "The page is not complete until local storage confirms it.",
                symbol: "externaldrive.fill",
                accent: .blue,
                showsProgress: true,
            )
        case .waitingForChange:
            LiveCaptureStatusDescriptor(
                title: "Page saved",
                detail: "Turn the page. Capture remains locked until the content changes.",
                symbol: "checkmark.circle.fill",
                accent: .green,
            )
        case .storagePaused:
            LiveCaptureStatusDescriptor(
                title: "Saving failed",
                detail: storageFailureDetail
                    ?? "The original was not confirmed in local storage.",
                symbol: "externaldrive.badge.exclamationmark",
                accent: .red,
            )
        case .paused:
            LiveCaptureStatusDescriptor(
                title: "Automatic capture paused",
                detail: "Resume the camera to continue document recognition.",
                symbol: "pause.circle.fill",
                accent: .yellow,
            )
        case .stopped, .searching, .adjusting, .stabilizing:
            preconditionFailure("Expected a capture operation state.")
        }
    }

    private static func adjustingDescriptor(
        for analysisResult: LiveCaptureAnalysisResult?,
    ) -> LiveCaptureStatusDescriptor {
        guard
            case let .adjusting(_, reasons) = analysisResult,
            let primaryReason = adjustmentPriority.first(where: reasons.contains)
        else {
            return LiveCaptureStatusDescriptor(
                title: "Adjust the document",
                detail: "Keep the full page visible, evenly lit, and still.",
                symbol: "viewfinder",
                accent: .orange,
            )
        }

        return LiveCaptureStatusDescriptor(
            title: primaryReason.title,
            detail: primaryReason.action,
            symbol: primaryReason.symbol,
            accent: .orange,
        )
    }

    private static let adjustmentPriority: [LiveCaptureAdjustmentReason] = [
        .documentMoving,
        .documentTooSmall,
        .tooDark,
        .tooBright,
        .clippedHighlights,
        .crushedShadows,
        .insufficientHistory,
    ]

    private init(
        title: String,
        detail: String,
        symbol: String,
        accent: Color,
        showsProgress: Bool = false,
    ) {
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.accent = accent
        self.showsProgress = showsProgress
    }
}

private extension LiveCaptureAdjustmentReason {
    var title: String {
        switch self {
        case .insufficientHistory:
            "Checking stability"
        case .documentTooSmall:
            "Move the document closer"
        case .documentMoving:
            "Hold the document still"
        case .insufficientSharpness:
            "Adjust the document"
        case .tooDark:
            "Add more light"
        case .tooBright:
            "Reduce the light"
        case .clippedHighlights:
            "Reduce glare"
        case .crushedShadows:
            "Light the shadowed area"
        }
    }

    var action: String {
        switch self {
        case .insufficientHistory:
            "Keep the page visible while PaperBook compares consecutive frames."
        case .documentTooSmall:
            "Bring the page closer while keeping all four edges in view."
        case .documentMoving:
            "Keep the page and camera still until automatic capture starts."
        case .insufficientSharpness:
            "Keep the full page visible while the camera checks the document."
        case .tooDark:
            "Increase even lighting across the page."
        case .tooBright:
            "Reduce direct light on the page."
        case .clippedHighlights:
            "Change the page angle or lighting to remove bright reflections."
        case .crushedShadows:
            "Add light to the darkest part of the page."
        }
    }

    var symbol: String {
        switch self {
        case .insufficientHistory:
            "clock.fill"
        case .documentTooSmall:
            "arrow.up.left.and.arrow.down.right"
        case .documentMoving:
            "hand.raised.fill"
        case .insufficientSharpness:
            "viewfinder"
        case .tooDark, .crushedShadows:
            "sun.min.fill"
        case .tooBright, .clippedHighlights:
            "sun.max.fill"
        }
    }
}
