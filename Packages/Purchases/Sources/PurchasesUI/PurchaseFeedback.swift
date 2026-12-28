import Core
import DesignSystem
import SwiftUI

/// The message that the paywall shows after a purchase or a restore.
struct PurchaseFeedback: Equatable {
    let message: String
    let icon: String
    let isError: Bool

    static func success(_ message: String) -> PurchaseFeedback {
        PurchaseFeedback(message: message, icon: "checkmark.seal.fill", isError: false)
    }

    static func pending(_ message: String) -> PurchaseFeedback {
        PurchaseFeedback(message: message, icon: "clock.badge.questionmark", isError: false)
    }

    static func failure(_ message: String) -> PurchaseFeedback {
        PurchaseFeedback(message: message, icon: "exclamationmark.triangle.fill", isError: true)
    }
}

struct PurchaseFeedbackView: View {
    let feedback: PurchaseFeedback

    var body: some View {
        Label(feedback.message, systemImage: feedback.icon)
            .font(.appSubheadline)
            .foregroundStyle(feedback.isError ? Color.red : Color.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.small)
            .background(Color.secondaryBackground, in: RoundedRectangle(cornerRadius: CornerRadius.medium))
            .accessibilityIdentifier(
                feedback.isError ? AccessibilityID.Paywall.errorMessage : AccessibilityID.Paywall.noticeMessage
            )
    }
}
