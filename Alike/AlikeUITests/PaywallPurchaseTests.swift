import StoreKitTest
import Testing
import XCUIAutomation

extension UITests {
    /// What the paywall does with the answers of StoreKit. `PaywallPlanTests` buys each plan.
    ///
    /// The system sheet of a purchase asks for an Apple Account, so no test opens it. A
    /// simulated error of the `SKTestSession` gives the same answers to the app.
    @MainActor struct PaywallPurchaseTests {
        private let yearlyID = "com.alike.app.pro.yearly"

        /// The same card opens the paywall before the purchase and the photos after it.
        @Test func purchaseOpensALockedFeature() async throws {
            let launch = AppLaunch(extraArguments: ["-AlikeFakePremiumFromStore", "YES"])
            try await withStoreKitTestApp(launch) { app, _ in
                try app.tapElement(AccessibilityID.TabBar.cleanup)
                try app.tapElement(AccessibilityID.Cleanup.screenshotsCategory)
                try app.requireElement(AccessibilityID.Paywall.yearlyPlan)
                #expect(!app.element(AccessibilityID.Details.photoTile).exists)
                try app.tapElement(AccessibilityID.Paywall.purchaseButton)
                try app.requireElement(AccessibilityID.Paywall.activeTitle)
                try app.closePaywall()

                try app.tapElement(AccessibilityID.Cleanup.screenshotsCategory)
                try app.requireElement(AccessibilityID.Details.photoTile)
                #expect(!app.element(AccessibilityID.Paywall.closeButton).exists)
            }
        }

        @Test func cancelledPurchaseShowsNoError() async throws {
            try await withPaywall(prepare: { session in
                try await session.setSimulatedError(.generic(.unknown), forAPI: .purchase)
            }) { app, session in
                // A new attempt removes the message of the last one. So the message of a failed
                // purchase shows that the cancelled purchase really ran.
                let errorMessage = app.element(AccessibilityID.Paywall.errorMessage)
                try app.tapElement(AccessibilityID.Paywall.purchaseButton)
                try app.requireElement(AccessibilityID.Paywall.errorMessage)

                try await session.setSimulatedError(.generic(.userCancelled), forAPI: .purchase)
                try app.tapElement(AccessibilityID.Paywall.purchaseButton)
                try #require(errorMessage.waitForNonExistence(timeout: 10), "The error of the failed purchase stays")
                #expect(!errorMessage.waitForExistence(timeout: 3))
                #expect(!app.element(AccessibilityID.Paywall.noticeMessage).exists)
                try requireNoPurchase(in: app, session)
            }
        }

        @Test func failedPurchaseShowsAnError() async throws {
            try await withPaywall(prepare: { session in
                try await session.setSimulatedError(.generic(.unknown), forAPI: .purchase)
            }) { app, session in
                try app.tapElement(AccessibilityID.Paywall.purchaseButton)
                try app.requireElement(AccessibilityID.Paywall.errorMessage)
                try requireNoPurchase(in: app, session)
            }
        }

        /// The app sees a new purchase without Restore. So the purchase is not verified at
        /// first, and the app does not accept it. Then Restore finds it as a verified one.
        @Test func restoreFindsAnActivePurchase() async throws {
            try await withPaywall(prepare: { session in
                try await session.setSimulatedError(.verification(.invalidSignature), forAPI: .verification)
                try await session.buyProduct(identifier: yearlyID)
            }) { app, session in
                #expect(session.allTransactions().map(\.productIdentifier) == [yearlyID])
                try await session.setSimulatedError(nil, forAPI: .verification)
                // Pro stays off until Restore.
                #expect(!app.element(AccessibilityID.Paywall.activeTitle).waitForExistence(timeout: 3))
                try app.tapElement(AccessibilityID.Paywall.restoreButton)
                try app.requireElement(AccessibilityID.Paywall.activeTitle)
                #expect(app.element(AccessibilityID.Paywall.purchaseButton).waitForNonExistence(timeout: 10))
            }
        }

        @Test func restoreWithoutAPurchaseSaysSo() async throws {
            try await withPaywall(extraArguments: ["-AppleLanguages", "(en)"]) { app, session in
                try app.tapElement(AccessibilityID.Paywall.restoreButton)
                // A successful restore has the same identifier, so the text matters.
                let notice = try app.requireElement(AccessibilityID.Paywall.noticeMessage)
                #expect(notice.label == "No active Alike Pro subscription was found.")
                #expect(!app.element(AccessibilityID.Paywall.errorMessage).exists)
                try requireNoPurchase(in: app, session)
            }
        }

        @Test func failedRestoreShowsAnError() async throws {
            try await withPaywall(prepare: { session in
                try await session.setSimulatedError(.generic(.unknown), forAPI: .appStoreSync)
            }) { app, session in
                try app.tapElement(AccessibilityID.Paywall.restoreButton)
                try app.requireElement(AccessibilityID.Paywall.errorMessage)
                try requireNoPurchase(in: app, session)
            }
        }

        /// Pro is off, and the paywall can sell again.
        private func requireNoPurchase(
            in app: XCUIApplication,
            _ session: SKTestSession,
            sourceLocation: SourceLocation = #_sourceLocation
        ) throws {
            let button = try app.requireElement(AccessibilityID.Paywall.purchaseButton, sourceLocation: sourceLocation)
            #expect(button.isEnabled, sourceLocation: sourceLocation)
            #expect(!app.element(AccessibilityID.Paywall.activeTitle).exists, sourceLocation: sourceLocation)
            #expect(session.allTransactions().isEmpty, sourceLocation: sourceLocation)
        }
    }
}
