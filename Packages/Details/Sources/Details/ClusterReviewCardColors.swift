import Core
import DesignSystem
import SwiftUI

/// The text colors of `ClusterReviewSummaryCard`. The card is light gray in light
/// mode, where the bright status colors are too pale for small text.
struct ClusterReviewCardColors {
    let colorScheme: ColorScheme

    var selection: Color {
        isDark ? .accent : .accentHighContrast
    }

    var secondary: Color {
        isDark ? .secondary : .primary.opacity(0.65)
    }

    func status(_ status: ClusterReviewStatus) -> Color {
        switch status {
        case .notReviewed:
            isDark ? .primary.opacity(0.85) : secondary
        case .needsReReview:
            isDark ? .statusNeedsReview : .statusNeedsReviewHighContrast
        case .inReview:
            isDark ? .statusInReview : .accentHighContrast
        case .reviewed:
            isDark ? .statusReviewed : .statusReviewedHighContrast
        }
    }

    private var isDark: Bool { colorScheme == .dark }
}
