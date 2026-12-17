import Core
import DesignSystem
import SwiftUI

/// The text a "Next step" card shows, split from the view so tests can read it.
struct ScannerNextStepContent: Equatable, Sendable {
    let symbol: String
    let title: String
    let detail: String
    /// `nil` for a tip with no action: the card is then plain text, not a button.
    let accessibilityHint: String?

    var isActionable: Bool { accessibilityHint != nil }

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
        case .educational(let index):
            return educational(index: index)
        }
    }

    /// The "all clean" tips. They teach and open nothing, so none can lead to the
    /// paywall. The index wraps, so a new count never crashes an old caller.
    private static func educational(index: Int) -> Self {
        let tips: [(title: String, detail: String)] = [
            (ScannerL10n.NextStep.educationalICloudTitle, ScannerL10n.NextStep.educationalICloudDetail),
            (ScannerL10n.NextStep.educationalHEIFTitle, ScannerL10n.NextStep.educationalHEIFDetail),
            (ScannerL10n.NextStep.educationalBestShotTitle, ScannerL10n.NextStep.educationalBestShotDetail),
        ]
        let tip = tips[((index % tips.count) + tips.count) % tips.count]
        return Self(symbol: "lightbulb", title: tip.title, detail: tip.detail, accessibilityHint: nil)
    }
}

/// One suggestion under the home hero. An actionable card is one button, so VoiceOver
/// reads the title and the detail as one phrase; a tip is one text element. Text styles
/// grow with Dynamic Type; at the default size `.headline` and `.footnote` are 17 and
/// 13 pt, the same as `.appHeadline` and `.appFootnote`.
struct ScannerNextStepCard: View {
    let content: ScannerNextStepContent
    let action: () -> Void

    var body: some View {
        if let hint = content.accessibilityHint {
            Button(action: action) {
                row(showsChevron: true)
            }
            .buttonStyle(.plain)
            .alikeGlassSurface(cornerRadius: CornerRadius.large)
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text(hint))
        } else {
            row(showsChevron: false)
                .alikeGlassSurface(cornerRadius: CornerRadius.large)
                .accessibilityElement(children: .combine)
        }
    }

    private func row(showsChevron: Bool) -> some View {
        HStack(spacing: Spacing.small) {
            Image(systemName: content.symbol)
                .font(.title3)
                .foregroundStyle(Color.accent)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                Text(content.title)
                    .font(.headline)
                    .fontDesign(.rounded)
                    .foregroundStyle(.primary)
                Text(content.detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: Spacing.small)
            if showsChevron {
                Image(systemName: "chevron.forward")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .padding(Spacing.medium)
    }
}
