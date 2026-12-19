import Core
import DesignSystem
import Purchases
import StoreKit
import SwiftUI

/// Keeps `SubscriptionStore.lifetimeEligibility` current while the paywall is on
/// screen: on appear, on every subscription status change, and on return to the
/// foreground. With a `nil` store it does nothing, so the paywall passes `nil`
/// while the lifetime flag is off.
struct LifetimeEligibilityRefresh: ViewModifier {
    let store: SubscriptionStore?
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .task {
                guard let store, store.lifetimeProductID != nil else { return }
                await store.refreshLifetimeEligibility()
                await store.observeSubscriptionStatusUpdates()
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active, let store, store.lifetimeProductID != nil else { return }
                Task { await store.refreshLifetimeEligibility() }
            }
    }
}

/// Replaces the lifetime card while an own subscription can still renew. Apple
/// would keep charging that subscription after a lifetime purchase, so the
/// customer cancels it in Manage Subscription first.
struct PaywallManageSubscriptionNotice: View {
    let store: SubscriptionStore
    let isDisabled: Bool

    /// Shown only after the products loaded, with the flag on, and while an own
    /// subscription can still renew.
    @MainActor
    static func isShown(for store: SubscriptionStore, showsLifetimeOption: Bool) -> Bool {
        store.productLoadState == .loaded && PaywallOption.showsManageSubscriptionNotice(
            hasLifetimeProduct: store.lifetimeProduct != nil,
            showsLifetimeOption: showsLifetimeOption,
            lifetimeEligibility: store.lifetimeEligibility
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Label {
                Text(PurchasesL10n.SubscriptionPaywall.lifetimeBlockedByRenewingSubscription)
                    .font(.appSubheadline)
                    .foregroundStyle(.secondary)
            } icon: {
                Image(systemName: "info.circle")
                    .foregroundStyle(Color.accent)
            }
            Button(PurchasesL10n.SubscriptionPaywall.manageSubscription, action: manageSubscriptions)
                .buttonStyle(.bordered)
                .disabled(isDisabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.medium)
        .background(Color.secondaryBackground, in: RoundedRectangle(cornerRadius: CornerRadius.large))
    }

    private func manageSubscriptions() {
        Task {
            #if os(iOS)
            let scene = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .first { $0.activationState == .foregroundActive }
            if let scene {
                do {
                    try await AppStore.showManageSubscriptions(in: scene)
                } catch {
                    let message = AppLog.tag(.error, "Manage subscriptions failed: \(error.localizedDescription)")
                    AppLog.ui.error("\(message, privacy: .public)")
                }
            }
            #endif
            // The sheet is closed now: the customer may have cancelled.
            await store.refreshLifetimeEligibility()
        }
    }
}
