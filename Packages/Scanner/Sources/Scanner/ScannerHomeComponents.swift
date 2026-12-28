import CleanupWorkspace
import Core
import DesignSystem
import SwiftUI

struct ScannerHomeHero: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let presentation: ScannerHomePresentation
    /// The live estimate. `nil` keeps the hero exactly as it was before the estimate.
    var estimate: ScannerHeroEstimateContent?
    /// A one-shot reaction that replaces the phase art for a moment. `nil` keeps the art.
    var celebrationCue: AlikeReactionCue?
    let onAction: (ScannerHomeAction) -> Void

    var body: some View {
        VStack(spacing: Spacing.medium) {
            ScannerHeroArtwork(
                cue: celebrationCue ?? presentation.cue,
                maximumWidth: heroWidth
            )
            .equatable()
            .id(artworkIdentity)
            .transition(.opacity)

            VStack(spacing: Spacing.xSmall) {
                Text(estimate?.title ?? presentation.title)
                    .font(estimate == nil ? .appTitle2 : .system(.title2, design: .rounded, weight: .semibold))
                    .foregroundStyle(.primary)

                if let estimate, estimate.title != nil {
                    estimateDetail(estimate.detail)
                }

                Text(presentation.message)
                    .font(estimate == nil ? .appBody : .body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let estimate, estimate.title == nil {
                    estimateDetail(estimate.detail)
                }
            }
            .multilineTextAlignment(.center)
            .modifier(ScannerHeroTextGrouping(isCombined: estimate != nil))

            if let progress = presentation.progress {
                scanProgress(progress)
            }

            actions
        }
        .frame(maxWidth: .infinity)
        .padding(Spacing.large)
        .alikeGlassSurface(cornerRadius: CornerRadius.large)
        .alikeAnimation(.appQuick, value: presentation.visualPhase)
        .alikeAnimation(.appQuick, value: celebrationCue?.id)
    }

    /// With an estimate the hero texts use text styles, so they grow with Dynamic
    /// Type. At the default size `.title2`, `.body` and `.subheadline` are 22, 17 and
    /// 15 pt, the same as `.appTitle2`, `.appBody` and `.appSubheadline`.
    private func estimateDetail(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The phase alone, as before, when no reaction plays.
    private var artworkIdentity: AnyHashable {
        if let celebrationCue { return AnyHashable(celebrationCue.id) }
        return AnyHashable(presentation.visualPhase)
    }

    private var heroWidth: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? 124 : 176
    }

    private func scanProgress(_ progress: Double) -> some View {
        VStack(spacing: Spacing.xSmall) {
            ProgressView(value: progress)
                .tint(Color.accent)

            Text(progress, format: .alikePercent)
                .font(.appSubheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .contentTransition(.numericText(value: progress))
        }
        .alikeAnimation(.linear(duration: 0.12), value: progress)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(ScannerL10n.ScannerHomeComponents.scanningProgress))
        .accessibilityValue(Text(progress.formatted(.alikePercent)))
        .accessibilityIdentifier(AccessibilityID.Scanner.scanProgress)
    }

    @ViewBuilder
    private var actions: some View {
        if let action = presentation.primaryAction,
           let title = presentation.primaryActionTitle
        {
            Button {
                onAction(action)
            } label: {
                Text(title)
                    .font(.appHeadline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityIdentifier(accessibilityIdentifier(for: action))
        }

        if let action = presentation.secondaryAction,
           let title = presentation.secondaryActionTitle
        {
            Button(title) { onAction(action) }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .accessibilityIdentifier(accessibilityIdentifier(for: action))
        }
    }

    private func accessibilityIdentifier(for action: ScannerHomeAction) -> String {
        switch action {
        case .startScanning: AccessibilityID.Scanner.scanButton
        case .openCleanup: AccessibilityID.Scanner.openCleanupButton
        }
    }
}

/// With an estimate, VoiceOver reads the title, the figure, its date and the message
/// as one phrase. Without one, the texts stay separate elements, as before.
private struct ScannerHeroTextGrouping: ViewModifier {
    let isCombined: Bool

    func body(content: Content) -> some View {
        if isCombined {
            content.accessibilityElement(children: .combine)
        } else {
            content
        }
    }
}

private struct ScannerHeroArtwork: View, Equatable {
    let cue: AlikeReactionCue
    let maximumWidth: CGFloat

    var body: some View {
        AlikeReactionView(cue: cue, maximumWidth: maximumWidth)
    }
}

struct ScannerLibraryStatusCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let summary: ScanSummary
    let isStale: Bool
    let allowance: ScannerAllowancePresentation?
    /// Replaces the summary's reclaimable figure. `nil` keeps the card as it was.
    var reclaimableBytes: Int64?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                Text(ScannerL10n.ScannerHomeComponents.libraryStatus)
                    .font(.appHeadline)

                Spacer()

                if isStale {
                    Text(ScannerL10n.ScannerHomeComponents.needsRefresh)
                        .font(.appCaption)
                        .foregroundStyle(Color.statusNeedsReview)
                }
            }

            metricLayout {
                metric(
                    value: summary.completedAt.alikeFormatted(date: .abbreviated, time: .omitted),
                    label: ScannerL10n.ScannerHomeComponents.lastScan
                )
                metric(
                    value: "\(summary.totalOpportunityCount)",
                    label: ScannerL10n.ScannerHomeComponents.opportunities
                )
                metric(
                    value: String.alikeByteCount(reclaimableBytes ?? summary.estimatedSavingsBytes),
                    label: ScannerL10n.ScannerHomeComponents.reclaimable
                )
            }

            if isStale {
                Text(ScannerL10n.ScannerHomeComponents.theseResultsFromBeforePhoto)
                    .font(.appFootnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let allowance {
                Divider()
                ScannerAllowanceRow(allowance: allowance)
            }
        }
        .padding(Spacing.medium)
        .alikeGlassSurface(cornerRadius: CornerRadius.large)
    }

    private func metricLayout(
        @ViewBuilder content: () -> some View
    ) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.small))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.small))
        return layout { content() }
    }

    private func metric(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xxSmall) {
            Text(value)
                .font(.appHeadline)
                .monospacedDigit()
                .foregroundStyle(.primary)
                // Side by side, a value that wraps drops its caption below the other two and the
                // row stops reading as one line of metrics. Traditional Chinese is where this
                // shows: "2026年8月11日" is wider than the abbreviated Latin date. In the stacked
                // accessibility layout there is nothing to stay level with, so wrapping is fine.
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 1 : 0.7)
            Text(label)
                .font(.appCaption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(value))
    }
}

struct ScannerScanScopeCard: View {
    let allowance: ScannerAllowancePresentation?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Text(ScannerL10n.ScannerHomeComponents.whatAlikeChecks)
                .font(.appHeadline)

            scopeRow(
                icon: "square.stack.3d.up.fill",
                title: ScannerL10n.ScannerHomeComponents.similarPhotos,
                message: ScannerL10n.ScannerHomeComponents.groupsPhotosThatLookAlike
            )
            scopeRow(
                icon: "camera.viewfinder",
                title: ScannerL10n.ScannerHomeComponents.screenshots,
                message: ScannerL10n.ScannerHomeComponents.screenCapturesThatMayNo
            )
            scopeRow(
                icon: "drop.triangle",
                title: ScannerL10n.ScannerHomeComponents.blurredPhotos,
                message: ScannerL10n.ScannerHomeComponents.likelyLowQualityPhotosReview
            )

            if let allowance {
                Divider()
                ScannerAllowanceRow(allowance: allowance)
            }
        }
        .padding(Spacing.medium)
        .alikeGlassSurface(cornerRadius: CornerRadius.large)
    }

    private func scopeRow(icon: String, title: String, message: String) -> some View {
        HStack(alignment: .top, spacing: Spacing.small) {
            Image(systemName: icon)
                .frame(width: 24)
                .foregroundStyle(Color.accent)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                Text(title).font(.appSubheadline.weight(.semibold))
                Text(message)
                    .font(.appFootnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct ScannerPremiumOfferCard: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.small) {
                Image(systemName: "sparkles.rectangle.stack.fill")
                    .font(.title3)
                    .foregroundStyle(Color.accent)

                VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                    Text(ScannerL10n.ScannerHomeComponents.unlockMoreWithAlikePro)
                        .font(.appHeadline)
                    Text(ScannerL10n.ScannerHomeComponents.unlockUnlimitedScansSmartCleanup)
                        .font(.appFootnote)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: Spacing.small)
                Image(systemName: "chevron.forward")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .padding(Spacing.medium)
        }
        .buttonStyle(.plain)
        .alikeGlassSurface(cornerRadius: CornerRadius.large)
        .accessibilityHint(Text(ScannerL10n.ScannerHomeComponents.opensTheUpgradeOptions))
        .accessibilityIdentifier(AccessibilityID.Scanner.premiumOfferButton)
    }
}

private struct ScannerAllowanceRow: View {
    let allowance: ScannerAllowancePresentation

    var body: some View {
        HStack(spacing: Spacing.small) {
            Image(systemName: "gauge.with.dots.needle.67percent")
                .foregroundStyle(Color.accent)
                .accessibilityHidden(true)
            Text(
                String(
                    format: ScannerL10n.ScannerHomeComponents.ofFreeScansRemaining,
                    allowance.remainingScans,
                    allowance.totalScans
                )
            )
            .font(.appFootnote)
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
