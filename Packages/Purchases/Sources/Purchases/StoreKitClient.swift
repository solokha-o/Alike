import Foundation
import StoreKit

protocol StoreKitClient: Sendable {
    func loadProducts(ids: Set<String>) async throws -> [StorefrontProduct]
    func purchase(productID: String) async throws -> StoreKitPurchaseOutcome
    func sync() async throws
    func currentEntitlements() async throws -> [StoreKitEntitlement]
    func transactionUpdates() -> AsyncStream<StoreKitTransactionUpdate>
    /// The subscription group ID of each product StoreKit returns for `productIDs`.
    /// StoreKit can omit a product without an error, so callers check coverage.
    func subscriptionGroupIDs(productIDs: Set<String>) async throws -> [String: String]
    /// Every status entry of one subscription group, own and family-shared.
    func subscriptionStatuses(groupID: String) async throws -> [SubscriptionStatusSnapshot]
    /// Fires when any subscription status changes.
    func subscriptionStatusUpdates() -> AsyncStream<Void>
}

struct AppStoreKitClient: StoreKitClient {
    func loadProducts(ids: Set<String>) async throws -> [StorefrontProduct] {
        let products = try await Product.products(for: ids)
        return products.map {
            StorefrontProduct(
                id: $0.id,
                displayName: $0.displayName,
                displayPrice: $0.displayPrice,
                price: $0.price
            )
        }
    }

    func purchase(productID: String) async throws -> StoreKitPurchaseOutcome {
        guard let product = try await Product.products(for: [productID]).first else {
            throw SubscriptionStoreError.purchaseFailed("The selected subscription product is unavailable.")
        }

        switch try await product.purchase() {
        case .success(let verification):
            switch verification {
            case .verified(let transaction):
                let entitlement = makeEntitlement(from: transaction, isVerified: true)
                await transaction.finish()
                return .success(entitlement)
            case .unverified(let transaction, _):
                return .success(makeEntitlement(from: transaction, isVerified: false))
            }
        case .pending:
            return .pending
        case .userCancelled:
            return .cancelled
        @unknown default:
            return .cancelled
        }
    }

    func sync() async throws {
        try await AppStore.sync()
    }

    func currentEntitlements() async throws -> [StoreKitEntitlement] {
        try Task.checkCancellation()
        var entitlements: [StoreKitEntitlement] = []
        for await verification in Transaction.currentEntitlements {
            try Task.checkCancellation()
            switch verification {
            case .verified(let transaction):
                entitlements.append(makeEntitlement(from: transaction, isVerified: true))
            case .unverified(let transaction, _):
                entitlements.append(makeEntitlement(from: transaction, isVerified: false))
            }
        }
        try Task.checkCancellation()
        return entitlements
    }

    func transactionUpdates() -> AsyncStream<StoreKitTransactionUpdate> {
        AsyncStream { continuation in
            let task = Task {
                for await verification in Transaction.updates {
                    switch verification {
                    case .verified(let transaction):
                        let entitlement = makeEntitlement(from: transaction, isVerified: true)
                        await transaction.finish()
                        continuation.yield(StoreKitTransactionUpdate(entitlement: entitlement))
                    case .unverified(let transaction, _):
                        continuation.yield(
                            StoreKitTransactionUpdate(
                                entitlement: makeEntitlement(from: transaction, isVerified: false)
                            )
                        )
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func subscriptionGroupIDs(productIDs: Set<String>) async throws -> [String: String] {
        let products = try await Product.products(for: productIDs)
        var groups: [String: String] = [:]
        for product in products {
            if let groupID = product.subscription?.subscriptionGroupID { groups[product.id] = groupID }
        }
        return groups
    }

    func subscriptionStatuses(groupID: String) async throws -> [SubscriptionStatusSnapshot] {
        let statuses = try await Product.SubscriptionInfo.status(for: groupID)
        return statuses.map(Self.makeSnapshot)
    }

    func subscriptionStatusUpdates() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let task = Task {
                for await _ in Product.SubscriptionInfo.Status.updates {
                    continuation.yield()
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func makeSnapshot(from status: Product.SubscriptionInfo.Status) -> SubscriptionStatusSnapshot {
        let transaction: Transaction
        let isTransactionVerified: Bool
        switch status.transaction {
        case .verified(let value):
            transaction = value
            isTransactionVerified = true
        case .unverified(let value, _):
            transaction = value
            isTransactionVerified = false
        }

        let renewalInfo: Product.SubscriptionInfo.RenewalInfo
        let isRenewalInfoVerified: Bool
        switch status.renewalInfo {
        case .verified(let value):
            renewalInfo = value
            isRenewalInfoVerified = true
        case .unverified(let value, _):
            renewalInfo = value
            isRenewalInfoVerified = false
        }

        return SubscriptionStatusSnapshot(
            productID: transaction.productID,
            state: makeState(status.state),
            isFamilyShared: transaction.ownershipType == .familyShared,
            isTransactionVerified: isTransactionVerified,
            isRenewalInfoVerified: isRenewalInfoVerified,
            willAutoRenew: renewalInfo.willAutoRenew,
            isInBillingRetry: renewalInfo.isInBillingRetry
        )
    }

    private static func makeState(_ state: Product.SubscriptionInfo.RenewalState) -> SubscriptionRenewalStateSnapshot {
        switch state {
        case .subscribed: .subscribed
        case .expired: .expired
        case .inBillingRetryPeriod: .inBillingRetryPeriod
        case .inGracePeriod: .inGracePeriod
        case .revoked: .revoked
        default: .unknown
        }
    }

    private func makeEntitlement(from transaction: Transaction, isVerified: Bool) -> StoreKitEntitlement {
        StoreKitEntitlement(
            productID: transaction.productID,
            expirationDate: transaction.expirationDate,
            revocationDate: transaction.revocationDate,
            isUpgraded: transaction.isUpgraded,
            isVerified: isVerified
        )
    }
}
