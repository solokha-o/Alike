import Core
import DesignSystem
import SwiftUI

/// The paywall's disclosure block: renewal, trial, the lifetime paragraph while
/// that option is shown, and the legal links. `Docs/legal/subscription-disclosure.md`
/// is the source of truth for every string here.
struct PaywallDisclosure: View {
    let showsLifetimeParagraph: Bool
    let legalLinks: SubscriptionLegalLinks

    var body: some View {
        VStack(spacing: Spacing.xSmall) {
            paragraph(PurchasesL10n.SubscriptionPaywall.subscriptionsRenewAutomaticallyUnlessCancelled)
                .accessibilityIdentifier(AccessibilityID.Paywall.renewalTerms)
            paragraph(PurchasesL10n.SubscriptionPaywall.yearlyPlanIncludes7Day)
                .accessibilityIdentifier(AccessibilityID.Paywall.trialTerms)

            if showsLifetimeParagraph {
                paragraph(PurchasesL10n.SubscriptionPaywall.lifetimeOneTimePurchaseNeverRenews)
            }

            HStack(spacing: Spacing.medium) {
                if let privacyPolicy = legalLinks.privacyPolicy {
                    Link(PurchasesL10n.SubscriptionPaywall.privacyPolicy, destination: privacyPolicy)
                }
                if let termsOfUse = legalLinks.termsOfUse {
                    Link(PurchasesL10n.SubscriptionPaywall.termsOfUse, destination: termsOfUse)
                }
            }
            .font(.appCaption)
        }
    }

    private func paragraph(_ text: String) -> some View {
        Text(text)
            .font(.appCaption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
    }
}
