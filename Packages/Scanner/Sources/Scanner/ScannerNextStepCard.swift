import Core
import DesignSystem
import SwiftUI

/// The text a "Next step" card shows, split from the view so tests can read it.
struct ScannerNextStepContent: Equatable, Sendable {
    let symbol: String
    let title: String
    let detail: String
    let accessibilityHint: String

    /// `nil` for a step the card does not show yet (the educational tips arrive with
    /// the "all clean" state).
    static func resolve(_ step: ScannerNextStep) -> Self? {
        switch step {
        case .resumeReview(let remainingGroups):
            return Self(
                symbol: "play.circle.fill",
                title: ScannerL10n.NextStep.resumeReviewTitle,
                detail: ScannerL10n.NextStep.resumeReviewDetail(remainingGroups),
                accessibilityHint: ScannerL10n.NextStep.opensCleanupHint
            )
        case .reviewSimilar(let groupCount, let bytes):
            return Self(
                symbol: "square.stack.3d.up.fill",
                title: ScannerL10n.NextStep.similarTitle,
                detail: ScannerL10n.NextStep.similarDetail(groupCount, String.alikeByteCount(bytes)),
                accessibilityHint: ScannerL10n.NextStep.opensCleanupHint
            )
        case .reviewCategory(.screenshots, let count, let bytes):
            return Self(
                symbol: "camera.viewfinder",
                title: ScannerL10n.NextStep.screenshotsTitle,
                detail: ScannerL10n.NextStep.screenshotsDetail(count, String.alikeByteCount(bytes)),
                accessibilityHint: ScannerL10n.NextStep.opensCleanupHint
            )
        case .reviewCategory(.blurredPhotos, let count, let bytes):
            return Self(
                symbol: "drop.triangle",
                title: ScannerL10n.NextStep.blurredTitle,
                detail: ScannerL10n.NextStep.blurredDetail(count, String.alikeByteCount(bytes)),
                accessibilityHint: ScannerL10n.NextStep.opensCleanupHint
            )
        case .refreshScan(let remainingFreeScans, let totalFreeScans):
            var detail = ScannerL10n.NextStep.refreshDetail
            if let remainingFreeScans {
                // Shown before the tap, so a free user knows the scan uses one of theirs.
                detail += "\n" + String(
                    format: ScannerL10n.ScannerHomeComponents.ofFreeScansRemaining,
                    remainingFreeScans,
                    totalFreeScans
                )
            }
            return Self(
                symbol: "arrow.clockwise.circle.fill",
                title: ScannerL10n.NextStep.refreshTitle,
                detail: detail,
                accessibilityHint: ScannerL10n.NextStep.startsScanHint
            )
        case .educational:
            return nil
        }
    }
}

/// One tappable suggestion under the home hero. The whole card is one button, so
/// VoiceOver reads the title and the detail as one phrase.
struct ScannerNextStepCard: View {
    let content: ScannerNextStepContent
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.small) {
                Image(systemName: content.symbol)
                    .font(.title3)
                    .foregroundStyle(Color.accent)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                    Text(content.title)
                        .font(.appHeadline)
                        .foregroundStyle(.primary)
                    Text(content.detail)
                        .font(.appFootnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: Spacing.small)
                Image(systemName: "chevron.forward")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .padding(Spacing.medium)
        }
        .buttonStyle(.plain)
        .alikeGlassSurface(cornerRadius: CornerRadius.large)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text(content.accessibilityHint))
    }
}
