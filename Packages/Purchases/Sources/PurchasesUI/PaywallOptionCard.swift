import DesignSystem
import SwiftUI

/// One selectable card on the paywall: a subscription plan or the lifetime purchase.
struct PaywallOptionCard: View {
    /// The words on the card.
    struct Content {
        let title: String
        let price: String
        let period: String
        let value: String
        let accessibilityHint: String
    }

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let content: Content
    let isSelected: Bool
    let isRecommended: Bool
    let usesGlass: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                HStack {
                    Text(content.title)
                        .font(.appHeadline)
                        .multilineTextAlignment(.leading)
                    Spacer()
                    selectionIndicator
                }

                Text(content.price)
                    .font(.appTitle3)
                    .monospacedDigit()

                Text(content.period)
                    .font(.appCaption)
                    .foregroundStyle(.secondary)

                Text(content.value)
                    .font(.appSubheadline)
                    .foregroundStyle(.secondary)

                if isRecommended {
                    Text(PurchasesL10n.SubscriptionPaywall.recommended)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accent)
                        .padding(.horizontal, Spacing.xSmall)
                        .padding(.vertical, Spacing.xxSmall)
                        .background(Color.accent.opacity(ColorOpacity.statusBackground), in: Capsule())
                }
            }
            .frame(
                maxWidth: .infinity,
                minHeight: horizontalSizeClass == .regular ? 124 : nil,
                alignment: .topLeading
            )
            .padding(Spacing.medium)
            .alikeGlassSurface(
                cornerRadius: CornerRadius.large,
                isInteractive: true,
                fallback: .secondaryBackground,
                usesGlass: usesGlass
            )
            .overlay {
                RoundedRectangle(cornerRadius: CornerRadius.large)
                    .stroke(isSelected ? Color.accent : Color.secondary.opacity(ColorOpacity.cardBorder), lineWidth: isSelected ? 2 : 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: CornerRadius.large))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(Text(content.accessibilityHint))
    }

    @ViewBuilder
    private var selectionIndicator: some View {
        let image = Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(isSelected ? Color.accent : Color.secondary)

        if reduceMotion {
            image
        } else {
            image.contentTransition(.symbolEffect(.replace))
        }
    }
}
