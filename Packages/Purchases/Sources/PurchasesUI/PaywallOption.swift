import Foundation
import Purchases

/// Switches for paywall experiments that ship in the binary before they go live.
public enum PaywallFeatureFlags {
    /// Experiment B: the lifetime purchase as a third paywall option.
    ///
    /// Off in every release build until the experiment starts. In a debug build,
    /// launch with `-ShowLifetimeOption` to see it against `Alike.storekit`.
    public static let showsLifetimeOption: Bool = {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-ShowLifetimeOption")
        #else
        return false
        #endif
    }()
}

/// One choice on the paywall. The lifetime purchase is not a `SubscriptionPlan`:
/// it has no period, no trial and no renewal, so it stays a separate case here
/// instead of a new case on the shipped, `Codable` plan enum.
enum PaywallOption: Hashable, Sendable {
    case plan(SubscriptionPlan)
    case lifetime

    /// The paywall's default selection.
    static let `default` = PaywallOption.plan(.yearly)

    /// The options the paywall shows, in order: the plans StoreKit returned, then
    /// the lifetime purchase when the flag is on, StoreKit returned it too, and
    /// the status check found no own subscription that can still charge.
    static func visibleOptions(
        loadedPlans: Set<SubscriptionPlan>,
        hasLifetimeProduct: Bool,
        showsLifetimeOption: Bool,
        lifetimeEligibility: LifetimeEligibility
    ) -> [PaywallOption] {
        let plans = SubscriptionPlan.presentationOrder
            .filter(loadedPlans.contains)
            .map(PaywallOption.plan)
        guard
            showsLifetimeOption,
            hasLifetimeProduct,
            lifetimeEligibility.allowsLifetimePurchase
        else { return plans }
        return plans + [.lifetime]
    }

    /// Whether the paywall replaces the lifetime card with the Manage
    /// Subscription notice. Always `false` while the experiment flag is off.
    static func showsManageSubscriptionNotice(
        hasLifetimeProduct: Bool,
        showsLifetimeOption: Bool,
        lifetimeEligibility: LifetimeEligibility
    ) -> Bool {
        showsLifetimeOption && hasLifetimeProduct && lifetimeEligibility == .blockedByRenewingSubscription
    }

    /// The selection to keep after the visible options change: the current one
    /// while it is still on screen, otherwise the default.
    func keptSelection(in visibleOptions: [PaywallOption]) -> PaywallOption {
        visibleOptions.contains(self) ? self : .default
    }

    /// Buys this option: a plan through `purchase(plan:)`, lifetime through
    /// `purchaseLifetime()`.
    @MainActor
    func purchase(using store: some PaywallPurchasing) async throws -> PurchaseOutcome {
        switch self {
        case .plan(let plan): try await store.purchase(plan: plan)
        case .lifetime: try await store.purchaseLifetime()
        }
    }

    /// Whether the paywall treats the customer as a lifetime owner. Always
    /// `false` while the experiment flag is off, so the paywall reads as before.
    static func ownsLifetime(
        entitledProductID: String?,
        lifetimeProductID: String?,
        showsLifetimeOption: Bool
    ) -> Bool {
        guard showsLifetimeOption, let entitledProductID else { return false }
        return entitledProductID == lifetimeProductID
    }
}

/// What the paywall says after Restore Purchases.
enum PaywallRestoreFeedback: Equatable {
    case nothingFound
    case lifetimeRestored
    case subscriptionRestored

    init(isPremium: Bool, ownsLifetime: Bool) {
        if !isPremium {
            self = .nothingFound
        } else if ownsLifetime {
            self = .lifetimeRestored
        } else {
            self = .subscriptionRestored
        }
    }

    var message: String {
        switch self {
        case .nothingFound: PurchasesL10n.SubscriptionPaywall.noActiveAlikeProSubscription
        case .lifetimeRestored: PurchasesL10n.SubscriptionPaywall.alikeProWasRestored
        case .subscriptionRestored: PurchasesL10n.SubscriptionPaywall.alikeProSubscriptionWasRestored
        }
    }
}

/// The two purchase calls the paywall makes, so tests can check which one an
/// option uses without StoreKit.
@MainActor
protocol PaywallPurchasing {
    func purchase(plan: SubscriptionPlan) async throws -> PurchaseOutcome
    func purchaseLifetime() async throws -> PurchaseOutcome
}

extension SubscriptionStore: PaywallPurchasing {}
