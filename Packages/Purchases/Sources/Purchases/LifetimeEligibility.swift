import Foundation

/// Whether the paywall may sell the lifetime purchase now.
///
/// Apple does not cancel an auto-renewable subscription when the customer buys
/// the lifetime product. A subscription in billing retry has already lost
/// Premium, but Apple keeps trying to charge it for up to 60 days. Selling
/// lifetime in that window, or next to any subscription that can still renew,
/// charges the customer twice for the same access.
public enum LifetimeEligibility: Equatable, Sendable {
    /// Not checked yet. Lifetime is not offered.
    case unknown
    /// StoreKit confirmed that no own subscription can renew and Premium is off.
    case eligible
    /// An own subscription can still renew, is in billing retry, or is in a grace
    /// period. The customer must cancel it in Manage Subscription first.
    case blockedByRenewingSubscription
    /// Premium is already active, or StoreKit reports an own subscription in its
    /// paid period even if the cached Premium state does not show it yet.
    case blockedByActivePremium
    /// A status lookup failed or StoreKit could not verify it. Lifetime is not
    /// offered until a later check succeeds.
    case unavailable

    public var allowsLifetimePurchase: Bool {
        self == .eligible
    }
}

/// The renewal state of one subscription status entry, as StoreKit reports it.
public enum SubscriptionRenewalStateSnapshot: Equatable, Sendable {
    case subscribed
    case expired
    case inBillingRetryPeriod
    case inGracePeriod
    case revoked
    case unknown
}

/// One entry of `Product.SubscriptionInfo.status(for:)`, reduced to the facts
/// the lifetime rule needs. Kept free of StoreKit types so the rule is testable.
public struct SubscriptionStatusSnapshot: Equatable, Sendable {
    public let productID: String
    public let state: SubscriptionRenewalStateSnapshot
    public let isFamilyShared: Bool
    public let isTransactionVerified: Bool
    public let isRenewalInfoVerified: Bool
    public let willAutoRenew: Bool
    public let isInBillingRetry: Bool

    public init(
        productID: String,
        state: SubscriptionRenewalStateSnapshot,
        isFamilyShared: Bool = false,
        isTransactionVerified: Bool = true,
        isRenewalInfoVerified: Bool = true,
        willAutoRenew: Bool,
        isInBillingRetry: Bool = false
    ) {
        self.productID = productID
        self.state = state
        self.isFamilyShared = isFamilyShared
        self.isTransactionVerified = isTransactionVerified
        self.isRenewalInfoVerified = isRenewalInfoVerified
        self.willAutoRenew = willAutoRenew
        self.isInBillingRetry = isInBillingRetry
    }
}

/// The result of the status lookup for one subscription group.
public enum SubscriptionGroupStatusLookup: Equatable, Sendable {
    case loaded([SubscriptionStatusSnapshot])
    case failed
}

/// The lifetime eligibility rule. Pure, so every case is unit-testable.
public enum LifetimeEligibilityRule {
    /// - Parameters:
    ///   - groups: One lookup for every known subscription group. An empty list
    ///     means no group ID was found, which fails closed.
    ///   - hasActivePremium: Whether a verified Premium entitlement is active.
    public static func evaluate(
        groups: [SubscriptionGroupStatusLookup],
        hasActivePremium: Bool
    ) -> LifetimeEligibility {
        if hasActivePremium { return .blockedByActivePremium }
        guard !groups.isEmpty else { return .unavailable }

        var isIncomplete = false
        var ownsActivePeriod = false
        for group in groups {
            guard case .loaded(let statuses) = group else {
                isIncomplete = true
                continue
            }
            for status in statuses {
                guard status.isTransactionVerified, status.isRenewalInfoVerified else {
                    isIncomplete = true
                    continue
                }
                if blocksLifetime(status) { return .blockedByRenewingSubscription }
                if status.state == .subscribed, !status.isFamilyShared { ownsActivePeriod = true }
                // A state this build does not know might still renew.
                if status.state == .unknown, !status.isFamilyShared { isIncomplete = true }
            }
        }
        if isIncomplete { return .unavailable }
        return ownsActivePeriod ? .blockedByActivePremium : .eligible
    }

    private static func blocksLifetime(_ status: SubscriptionStatusSnapshot) -> Bool {
        // A family member's renewal is not this customer's charge.
        guard !status.isFamilyShared else { return false }
        // Apple refunded or revoked it: nothing renews.
        guard status.state != .revoked else { return false }
        switch status.state {
        case .inBillingRetryPeriod, .inGracePeriod:
            return true
        case .subscribed, .expired, .revoked, .unknown:
            return status.willAutoRenew || status.isInBillingRetry
        }
    }
}
