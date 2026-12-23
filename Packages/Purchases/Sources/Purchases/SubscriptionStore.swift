import Core
import Foundation
import Observation

@MainActor
@Observable
public final class SubscriptionStore: PremiumAccessControlling {
    public private(set) var products: [SubscriptionPlan: SubscriptionProduct] = [:]
    /// The lifetime product, when the catalog has one and StoreKit returned it.
    /// Its absence never fails `loadProducts`: the plans load without it.
    public private(set) var lifetimeProduct: LifetimeProduct?
    public private(set) var productLoadState: ProductLoadState = .idle
    public private(set) var entitlementState: PremiumEntitlementState = .unknown
    public private(set) var lastError: SubscriptionStoreError?
    /// Set once the latest reconciliation attempt finishes — verified, failed or
    /// offline alike — so a failed check falls back to the cached state rather than
    /// holding callers forever. See `PremiumAccessControlling.isEntitlementSettled`.
    public private(set) var isEntitlementSettled = false
    /// Whether the lifetime purchase may be sold now. Only
    /// `refreshLifetimeEligibility()` changes it, so it stays `.unknown` until
    /// the paywall asks: nothing checks it while the lifetime option is off.
    public private(set) var lifetimeEligibility: LifetimeEligibility = .unknown

    private let catalog: SubscriptionCatalog
    private let client: any StoreKitClient
    private let defaults: UserDefaults
    private let cacheKey: String
    private var updatesTask: Task<Void, Never>?
    private var hasStarted = false
    private var reconciliationGeneration = 0
    private var eligibilityGeneration = 0

    public init(catalog: SubscriptionCatalog = .production) {
        self.catalog = catalog
        client = AppStoreKitClient()
        defaults = .standard
        cacheKey = AppPreferenceKey.Premium.subscriptionEntitlement
    }

    init(
        catalog: SubscriptionCatalog,
        client: any StoreKitClient,
        defaults: UserDefaults = .standard,
        cacheKey: String = AppPreferenceKey.Premium.subscriptionEntitlement
    ) {
        self.catalog = catalog
        self.client = client
        self.defaults = defaults
        self.cacheKey = cacheKey
    }

    public func access(
        to feature: PremiumFeature,
        context: PremiumAccessContext
    ) -> PremiumAccessDecision {
        PremiumAccessPolicy.decision(
            for: feature,
            context: context,
            isPremium: entitlementState.isPremium
        )
    }

    public func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        loadCachedEntitlement()
        startTransactionObservation()
        await refreshEntitlements()
        await loadProducts()
    }

    public func loadProducts() async {
        guard catalog.isConfigured else {
            products = [:]
            lifetimeProduct = nil
            productLoadState = .unconfigured
            return
        }

        products = [:]
        lifetimeProduct = nil
        productLoadState = .loading
        do {
            let storefrontProducts = try await client.loadProducts(ids: catalog.storefrontProductIDs)
            var loadedProducts: [SubscriptionPlan: SubscriptionProduct] = [:]
            var loadedLifetimeProduct: LifetimeProduct?
            for product in storefrontProducts {
                if product.id == catalog.lifetimeProductID {
                    loadedLifetimeProduct = LifetimeProduct(
                        id: product.id,
                        displayName: product.displayName,
                        displayPrice: product.displayPrice,
                        price: product.price
                    )
                    continue
                }
                // Only the product a plan sells today: an additional ID is never offered.
                guard
                    let plan = catalog.plan(for: product.id),
                    catalog.productID(for: plan) == product.id
                else { continue }
                loadedProducts[plan] = SubscriptionProduct(
                    id: product.id,
                    plan: plan,
                    displayName: product.displayName,
                    displayPrice: product.displayPrice,
                    price: product.price
                )
            }

            guard loadedProducts.count == SubscriptionPlan.allCases.count else {
                throw SubscriptionStoreError.productLoadingFailed("One or more subscription products are unavailable.")
            }
            products = loadedProducts
            lifetimeProduct = loadedLifetimeProduct
            productLoadState = .loaded
            lastError = nil
        } catch let error as SubscriptionStoreError {
            productLoadState = .failed(error.localizedDescription)
            lastError = error
        } catch {
            let storeError = SubscriptionStoreError.productLoadingFailed(error.localizedDescription)
            productLoadState = .failed(storeError.localizedDescription)
            lastError = storeError
        }
    }

    public func refreshEntitlements() async {
        guard catalog.isConfigured else {
            // Nothing will ever be verified; the cache is the final answer.
            isEntitlementSettled = true
            return
        }
        await reconcileEntitlements()
    }

    public func purchase(plan: SubscriptionPlan) async throws -> PurchaseOutcome {
        guard let productID = catalog.productID(for: plan) else {
            throw SubscriptionStoreError.catalogNotConfigured
        }
        guard products[plan] != nil else {
            throw SubscriptionStoreError.productUnavailable(plan)
        }
        return try await purchase(productID: productID)
    }

    /// The catalog's lifetime product ID, known before StoreKit loads the product.
    public var lifetimeProductID: String? {
        catalog.lifetimeProductID
    }

    /// Buys the non-expiring Premium product. It must have loaded first.
    public func purchaseLifetime() async throws -> PurchaseOutcome {
        guard let productID = catalog.lifetimeProductID else {
            throw SubscriptionStoreError.catalogNotConfigured
        }
        guard lifetimeProduct?.id == productID else {
            let error = SubscriptionStoreError.purchaseFailed("The lifetime purchase is unavailable.")
            lastError = error
            throw error
        }
        // Check again right before the purchase: the status can change while the
        // paywall is open, and Apple never cancels a subscription for us.
        // Use this check's own answer: a newer refresh may still be in flight.
        guard await refreshLifetimeEligibility().allowsLifetimePurchase else {
            lastError = nil
            return .lifetimeNotEligible
        }
        return try await purchase(productID: productID)
    }

    private func purchase(productID: String) async throws -> PurchaseOutcome {
        do {
            switch try await client.purchase(productID: productID) {
            case .success(let entitlement):
                guard entitlement.isVerified else {
                    throw SubscriptionStoreError.purchaseFailed("The purchase could not be verified.")
                }
                applyEntitlements([entitlement])
                lastError = nil
                return .purchased
            case .pending:
                lastError = nil
                return .pending
            case .cancelled:
                lastError = nil
                return .cancelled
            }
        } catch let error as SubscriptionStoreError {
            lastError = error
            throw error
        } catch {
            let storeError = SubscriptionStoreError.purchaseFailed(error.localizedDescription)
            lastError = storeError
            throw storeError
        }
    }

    public func restorePurchases() async throws {
        do {
            try await client.sync()
            await refreshEntitlements()
            lastError = nil
        } catch {
            let storeError = SubscriptionStoreError.restoreFailed(error.localizedDescription)
            lastError = storeError
            throw storeError
        }
    }

    public func stop() {
        updatesTask?.cancel()
        updatesTask = nil
        hasStarted = false
    }

    private func startTransactionObservation() {
        updatesTask?.cancel()
        updatesTask = Task { [weak self, client] in
            for await update in client.transactionUpdates() {
                guard let self else { return }
                await reconcileEntitlements(supplementing: update.entitlement)
            }
        }
    }

    private func reconcileEntitlements(supplementing supplementalEntitlement: StoreKitEntitlement? = nil) async {
        guard catalog.isConfigured else { return }

        reconciliationGeneration &+= 1
        let generation = reconciliationGeneration
        // Only the latest attempt settles: a superseded one returning first must not
        // declare the cache final while a newer check is still in flight.
        defer {
            if generation == reconciliationGeneration { isEntitlementSettled = true }
        }

        do {
            var entitlements = try await client.currentEntitlements()
            try Task.checkCancellation()
            guard generation == reconciliationGeneration else { return }

            if let supplementalEntitlement, supplementalEntitlement.isVerified {
                entitlements.removeAll { $0.productID == supplementalEntitlement.productID }
                entitlements.append(supplementalEntitlement)
            }

            applyEntitlements(entitlements)
        } catch is CancellationError {
            guard
                generation == reconciliationGeneration,
                let supplementalEntitlement,
                supplementalEntitlement.isVerified
            else { return }
            applyEntitlements([supplementalEntitlement])
        } catch {
            guard
                generation == reconciliationGeneration,
                let supplementalEntitlement,
                supplementalEntitlement.isVerified
            else { return }
            applyEntitlements([supplementalEntitlement])
        }
    }

    private func applyEntitlements(_ entitlements: [StoreKitEntitlement]) {
        let entitlement = activeEntitlement(in: entitlements)
        setEntitlementState(
            PremiumEntitlementState(
                isPremium: entitlement != nil,
                source: .verified,
                productID: entitlement?.productID,
                expirationDate: entitlement?.expirationDate
            )
        )
    }

    private func activeEntitlement(in entitlements: [StoreKitEntitlement]) -> StoreKitEntitlement? {
        let now = Date()
        return entitlements
            .filter {
                $0.isVerified &&
                    $0.revocationDate == nil &&
                    !$0.isUpgraded &&
                    ($0.expirationDate == nil || $0.expirationDate! > now) &&
                    catalog.grantsPremium(productID: $0.productID)
            }
            // A lifetime purchase (no expiration date) outranks any subscription,
            // including one that expires at `.distantFuture`.
            .max { lhs, rhs in
                switch (lhs.expirationDate, rhs.expirationDate) {
                case (nil, _): false
                case (_, nil): true
                case (let lhsDate?, let rhsDate?): lhsDate < rhsDate
                }
            }
    }

    private func loadCachedEntitlement() {
        guard
            let data = defaults.data(forKey: cacheKey),
            let cached = try? JSONDecoder().decode(PremiumEntitlementState.self, from: data)
        else { return }

        let isKnownExpired = cached.expirationDate.map { $0 <= Date() } ?? false
        entitlementState = PremiumEntitlementState(
            isPremium: cached.isPremium && !isKnownExpired,
            source: .cached,
            productID: isKnownExpired ? nil : cached.productID,
            expirationDate: cached.expirationDate
        )
    }

    private func setEntitlementState(_ state: PremiumEntitlementState) {
        entitlementState = state
        if let data = try? JSONEncoder().encode(state) {
            defaults.set(data, forKey: cacheKey)
        }
    }
}

// MARK: - Lifetime eligibility

extension SubscriptionStore {
    /// Reads the status of every known subscription group from StoreKit and
    /// updates `lifetimeEligibility`. Any failure leaves lifetime blocked.
    @discardableResult
    public func refreshLifetimeEligibility() async -> LifetimeEligibility {
        guard catalog.lifetimeProductID != nil else {
            lifetimeEligibility = .unavailable
            return .unavailable
        }
        eligibilityGeneration &+= 1
        let generation = eligibilityGeneration

        let groups: [SubscriptionGroupStatusLookup]
        do {
            let productIDs = catalog.subscriptionProductIDs
            let groupsByProduct = try await client.subscriptionGroupIDs(productIDs: productIDs)
            var lookups: [SubscriptionGroupStatusLookup] = []
            // A product StoreKit left out may be the only one in its group.
            if !productIDs.isSubset(of: groupsByProduct.keys) { lookups.append(.failed) }
            for groupID in Set(groupsByProduct.values).sorted() {
                do {
                    lookups.append(.loaded(try await client.subscriptionStatuses(groupID: groupID)))
                } catch {
                    lookups.append(.failed)
                }
            }
            groups = lookups
        } catch {
            groups = [.failed]
        }
        let eligibility = LifetimeEligibilityRule.evaluate(
            groups: groups,
            hasActivePremium: entitlementState.isPremium
        )
        // A newer check started meanwhile: it owns the stored answer.
        if generation == eligibilityGeneration { lifetimeEligibility = eligibility }
        return eligibility
    }

    /// Refreshes `lifetimeEligibility` on every subscription status change until
    /// the calling task is cancelled. The paywall runs it while it is on screen.
    public func observeSubscriptionStatusUpdates() async {
        for await _ in client.subscriptionStatusUpdates() {
            guard !Task.isCancelled else { return }
            await refreshLifetimeEligibility()
        }
    }
}

#if DEBUG
extension SubscriptionStore {
    /// The App Store answer with the saved Premium status in `defaults`, so a fake
    /// library session does not read or change the status of the real app.
    public convenience init(catalog: SubscriptionCatalog, defaults: UserDefaults) {
        self.init(catalog: catalog, client: AppStoreKitClient(), defaults: defaults)
    }
}

@MainActor
public final class DebugPremiumAccessController: PremiumAccessControlling {
    private let base: any PremiumAccessControlling
    private let defaults: UserDefaults

    public init(base: any PremiumAccessControlling, defaults: UserDefaults = .standard) {
        self.base = base
        self.defaults = defaults
    }

    public var entitlementState: PremiumEntitlementState { base.entitlementState }
    public var isEntitlementSettled: Bool { base.isEntitlementSettled }

    public func access(
        to feature: PremiumFeature,
        context: PremiumAccessContext
    ) -> PremiumAccessDecision {
        if defaults.bool(forKey: feature.debugOverrideDefaultsKey) {
            return .allowed
        }
        return base.access(to: feature, context: context)
    }
}
#endif
