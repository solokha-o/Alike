import Core
import DesignSystem
import SwiftUI

struct CleanupCategoriesCard: View {
    let categories: [CleanupCategorySummary]
    let isLocked: (CleanupCategoryKind) -> Bool
    let onTap: (CleanupCategorySummary) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text(CleanupL10n.Main.smartCleanup)
                .font(.appHeadline)

            ForEach(categories) { category in
                Button {
                    onTap(category)
                } label: {
                    HStack {
                        Image(systemName: category.kind.presentation.systemImageName)
                            .foregroundStyle(Color.accent)
                        VStack(alignment: .leading) {
                            Text(category.kind.presentation.title)
                                .font(.appHeadline)
                            Text(CleanupPresentation.categoryDetail(category))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: isLocked(category.kind) ? "lock.fill" : "chevron.forward")
                            .foregroundStyle(.secondary)
                    }
                    .padding(Spacing.small)
                    .background(
                        Color.secondary.opacity(ColorOpacity.statusBackground),
                        in: RoundedRectangle(cornerRadius: CornerRadius.small)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    Text(CleanupPresentation.categoryAccessibilityLabel(category, isLocked: isLocked(category.kind)))
                )
                .accessibilityHint(
                    Text(
                        isLocked(category.kind)
                            ? CleanupL10n.Main.opensTheUpgradeOptions
                            : CleanupL10n.Main.openThisCleanupCategory
                    )
                )
                .accessibilityIdentifier(accessibilityIdentifier(for: category.kind))
            }
        }
        .padding(Spacing.medium)
        .alikeGlassSurface()
    }

    private func accessibilityIdentifier(for kind: CleanupCategoryKind) -> String {
        switch kind {
        case .screenshots: AccessibilityID.Cleanup.screenshotsCategory
        case .blurredPhotos: AccessibilityID.Cleanup.blurredPhotosCategory
        }
    }
}

#Preview("Categories Card") {
    CleanupCategoriesCard(
        categories: [
            CleanupCategorySummary(kind: .screenshots, assetCount: 12, estimatedSavingsBytes: 4_000_000),
            CleanupCategorySummary(kind: .blurredPhotos, assetCount: 3, estimatedSavingsBytes: 900_000),
        ],
        isLocked: { $0 == .blurredPhotos },
        onTap: { _ in }
    )
    .padding()
}
