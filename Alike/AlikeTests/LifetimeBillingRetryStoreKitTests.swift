import Foundation
import StoreKit
import StoreKitTest
import Testing
@testable import Purchases

/// Reproduces the double charge the lifetime gate prevents, against the shipped
/// `Alike.storekit`: a monthly subscription fails to renew, loses Premium and
/// enters billing retry. Apple keeps retrying it, so a lifetime purchase in that
/// window charges the customer twice.
///
/// The session reads `Alike.storekit` from the source tree and changes only its
/// own in-memory copy: the shipped file keeps its defaults.
@MainActor
@Suite(.serialized)
struct LifetimeBillingRetryStoreKitTests {
    private static let monthlyID = "com.alike.app.pro.monthly"
    private static let lifetimeID = "com.alike.app.pro.lifetime"

    private static var configurationURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Configuration/Alike.storekit")
    }

    private func makeSession() throws -> SKTestSession {
        let session = try SKTestSession(contentsOf: Self.configurationURL)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        session.billingGracePeriodIsEnabled = false
        return session
    }

    private func makeStore() -> SubscriptionStore {
        let defaults = UserDefaults(suiteName: "LifetimeBillingRetryStoreKitTests.\(UUID().uuidString)")!
        return SubscriptionStore(
            catalog: .production,
            client: AppStoreKitClient(),
            defaults: defaults,
            cacheKey: UUID().uuidString
        )
    }

    /// Buys the monthly plan, lets its renewal fail into billing retry, and waits
    /// until the paid period ends, so Premium is off while Apple keeps retrying.
    private func enterBillingRetry(_ session: SKTestSession, store: SubscriptionStore) async throws -> UInt {
        session.timeRate = .oneRenewalEveryTwoSeconds
        session.shouldEnterBillingRetryOnRenewal = true
        try await session.buyProduct(identifier: Self.monthlyID)
        let state = try await waitForMonthlyState(.inBillingRetryPeriod)
        try #require(state == .inBillingRetryPeriod)
        for _ in 0 ..< 40 {
            await store.refreshEntitlements()
            if !store.entitlementState.isPremium { break }
            try await Task.sleep(for: .milliseconds(250))
        }
        // Freeze the clock: at two seconds a month, the 60-day retry window
        // would end within the test.
        session.timeRate = .realTime
        let transaction = try #require(
            session.allTransactions().last { $0.productIdentifier == Self.monthlyID }
        )
        return transaction.identifier
    }

    private func finish(_ session: SKTestSession) {
        session.shouldEnterBillingRetryOnRenewal = false
        session.timeRate = .realTime
        session.clearTransactions()
    }

    private func monthlyStatus() async throws -> Product.SubscriptionInfo.Status? {
        let product = try #require(try await Product.products(for: [Self.monthlyID]).first)
        let groupID = try #require(product.subscription?.subscriptionGroupID)
        return try await Product.SubscriptionInfo.status(for: groupID).first { status in
            guard case .verified(let transaction) = status.transaction else { return false }
            return transaction.productID == Self.monthlyID
        }
    }

    private func waitForMonthlyState(
        _ expected: Product.SubscriptionInfo.RenewalState
    ) async throws -> Product.SubscriptionInfo.RenewalState? {
        var state: Product.SubscriptionInfo.RenewalState?
        for _ in 0 ..< 60 {
            state = try await monthlyStatus()?.state
            if state == expected { return state }
            try await Task.sleep(for: .milliseconds(250))
        }
        return state
    }

    /// Before the fix: Premium is off in billing retry, which was the only gate,
    /// and a lifetime purchase leaves the failing subscription renewing.
    @Test func testBillingRetryWithoutTheGateAllowsADoubleCharge() async throws {
        let session = try makeSession()
        defer { finish(session) }
        let store = makeStore()
        _ = try await enterBillingRetry(session, store: store)
        #expect(!store.entitlementState.isPremium)

        // What the old paywall allowed: a lifetime purchase while Premium is off.
        try await session.buyProduct(identifier: Self.lifetimeID)

        let lifetime = session.allTransactions().filter { $0.productIdentifier == Self.lifetimeID }
        #expect(lifetime.count == 1)

        // Apple still retries the subscription: the customer is charged twice.
        let status = try #require(try await monthlyStatus())
        guard case .verified(let renewalInfo) = status.renewalInfo else {
            Issue.record("Renewal info was not verified.")
            return
        }
        #expect(
            status.state == .inBillingRetryPeriod || renewalInfo.isInBillingRetry,
            "state \(String(describing: status.state)), retry \(renewalInfo.isInBillingRetry)"
        )
        #expect(renewalInfo.willAutoRenew, "willAutoRenew is false")
    }

    /// After the fix: the gate blocks lifetime in billing retry, and lifts the
    /// block to Premium again once the billing issue is resolved.
    @Test func testTheGateBlocksLifetimeInBillingRetryAndAfterRecovery() async throws {
        let session = try makeSession()
        defer { finish(session) }
        let store = makeStore()
        let transactionID = try await enterBillingRetry(session, store: store)
        await store.loadProducts()
        #expect(!store.entitlementState.isPremium)
        #expect(store.lifetimeProduct?.id == Self.lifetimeID)

        await store.refreshLifetimeEligibility()
        #expect(store.lifetimeEligibility == .blockedByRenewingSubscription)

        let outcome = try await store.purchaseLifetime()
        #expect(outcome == .lifetimeNotEligible)
        #expect(!session.allTransactions().contains { $0.productIdentifier == Self.lifetimeID })

        // Recovery: Apple charges the renewal and Premium comes back.
        try session.resolveIssueForTransaction(identifier: transactionID)
        _ = try await waitForMonthlyState(.subscribed)
        for _ in 0 ..< 40 {
            await store.refreshEntitlements()
            if store.entitlementState.isPremium { break }
            try await Task.sleep(for: .milliseconds(250))
        }
        #expect(store.entitlementState.isPremium)
        await store.refreshLifetimeEligibility()
        #expect(store.lifetimeEligibility == .blockedByActivePremium)
    }
}
