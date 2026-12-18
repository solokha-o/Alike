import DesignSystem
import SwiftUI

/// The icon and title of the review status in `ClusterReviewSummaryCard`. The
/// icon frame grows with the caption text, so the icon keeps its gap at large
/// text sizes.
struct ClusterReviewStatusContent: View {
    let title: String
    let iconName: String

    @ScaledMetric(relativeTo: .caption) private var iconSide: CGFloat = 12

    var body: some View {
        HStack(spacing: Spacing.xxSmall) {
            Image(systemName: iconName)
                .font(.caption.weight(.semibold))
                .frame(width: iconSide, height: iconSide)

            Text(title)
                .font(.caption.weight(.semibold))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
