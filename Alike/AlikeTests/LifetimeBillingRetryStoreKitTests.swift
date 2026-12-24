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

    /// Buys the monthly plan, fails its renewal into billing retry, and ends the
    /// paid period, so Premium is off while Apple keeps retrying.
    ///
    /// The clock stays at real time, where the retry window is 60 days long. An
    /// accelerated `timeRate` shortens the window too (four seconds at two seconds a
    /// month), and StoreKit can take longer than that to answer one status request.
    private func enterBillingRetry(_ session: SKTestSession, store: SubscriptionStore) async throws -> UInt {
        session.shouldEnterBillingRetryOnRenewal = true
        var failedRenewalID: UInt?
        for _ in 0 ..< 5 where failedRenewalID == nil {
            failedRenewalID = try await failRenewal(session)
        }
        let transactionID = try #require(failedRenewalID, "The paid period did not end in five attempts.")

        try await poll {
            await store.refreshEntitlements()
            return !store.entitlementState.isPremium
        }
        try await poll {
            guard let renewalInfo = try await monthlyRenewalInfo() else { return false }
            return renewalInfo.isInBillingRetry && renewalInfo.willAutoRenew
        }
        return transactionID
    }

    /// Returns the failed renewal, or nil if a paid period is still open. The host app
    /// also finishes purchases, and a finish that overlaps the forced renewal can put
    /// back the paid month that the renewal ended.
    private func failRenewal(_ session: SKTestSession) async throws -> UInt? {
        session.clearTransactions()
        try await session.buyProduct(identifier: Self.monthlyID)
        try session.forceRenewalOfSubscription(productIdentifier: Self.monthlyID)
        try await poll { try await monthlyStatus()?.state == .inBillingRetryPeriod }
        let renewalInfo = try #require(try await monthlyRenewalInfo())
        try #require(renewalInfo.willAutoRenew)
        let failedRenewal = try #require(
            session.allTransactions().first { $0.productIdentifier == Self.monthlyID && $0.hasPurchaseIssue }
        )

        // The test session gives the failed renewal a new paid month. End it, and turn
        // auto-renew back on: only `expireSubscription` turned it off.
        try session.expireSubscription(productIdentifier: Self.monthlyID)
        try session.enableAutoRenewForTransaction(identifier: failedRenewal.identifier)
        let hasOpenPeriod = session.allTransactions().contains { ($0.expirationDate ?? .distantFuture) > .now }
        return hasOpenPeriod ? nil : failedRenewal.identifier
    }

    private func finish(_ session: SKTestSession) {
        session.shouldEnterBillingRetryOnRenewal = false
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

    private func monthlyRenewalInfo() async throws -> Product.SubscriptionInfo.RenewalInfo? {
        guard case .verified(let renewalInfo) = try await monthlyStatus()?.renewalInfo else { return nil }
        return renewalInfo
    }

    /// Repeats `condition` until it is true, and fails the test after 15 seconds of pauses.
    private func poll(
        sourceLocation: SourceLocation = #_sourceLocation,
        until condition: () async throws -> Bool
    ) async throws {
        for _ in 0 ..< 60 {
            if try await condition() { return }
            try await Task.sleep(for: .milliseconds(250))
        }
        try #require(try await condition(), sourceLocation: sourceLocation)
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

        // Recovery: Apple charges the renewal and Premium comes back. Without the
        // reset, the recovered subscription fails its next renewal at once.
        session.shouldEnterBillingRetryOnRenewal = false
        try session.resolveIssueForTransaction(identifier: transactionID)
        try await poll { try await monthlyStatus()?.state == .subscribed }
        try await poll {
            await store.refreshEntitlements()
            return store.entitlementState.isPremium
        }
        await store.refreshLifetimeEligibility()
        #expect(store.lifetimeEligibility == .blockedByActivePremium)
    }
}
