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
    /// the lifetime purchase when the flag is on and StoreKit returned it too.
    static func visibleOptions(
        loadedPlans: Set<SubscriptionPlan>,
        hasLifetimeProduct: Bool,
        showsLifetimeOption: Bool
    ) -> [PaywallOption] {
        let plans = SubscriptionPlan.presentationOrder
            .filter(loadedPlans.contains)
            .map(PaywallOption.plan)
        guard showsLifetimeOption, hasLifetimeProduct else { return plans }
        return plans + [.lifetime]
    }
}
