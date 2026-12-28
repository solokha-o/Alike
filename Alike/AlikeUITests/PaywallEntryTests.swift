import Testing
import XCUIAutomation

extension UITests {
    /// The ways to the paywall. Two more are in other suites: Settings in `IdentifierTests`,
    /// and the scan limit in `ScannerTests`.
    ///
    /// Each way has its own title on the paywall. A test compares the English title, because
    /// nothing else on the screen tells the paywalls apart.
    @MainActor struct PaywallEntryTests {
        @Test(arguments: [
            AccessibilityID.Cleanup.screenshotsCategory,
            AccessibilityID.Cleanup.blurredPhotosCategory,
        ])
        func lockedCategory(identifier: String) async throws {
            try await withStoreKitTestApp(AppLaunch(isEnglish: true)) { app, _ in
                try app.tapElement(AccessibilityID.TabBar.cleanup)
                let category = try app.requireElement(identifier)
                // The label starts with the name of the category, for example "Blurred Photos. 2 items".
                let name = try #require(category.label.components(separatedBy: ". ").first)
                category.tap()
                try expectPaywall(in: app, title: "Unlock \(name) with Alike Pro")
                try app.requireElement(identifier)
            }
        }

        @Test func moreThanOneSelectedPhoto() async throws {
            try await withStoreKitTestApp(AppLaunch(fakeLibrary: "oneCluster", isEnglish: true)) { app, _ in
                try app.tapElement(AccessibilityID.TabBar.cleanup)
                try app.tapElement(AccessibilityID.Cleanup.clusterCard)
                try app.requireElement(AccessibilityID.Details.photoTile)
                let tiles = app.buttons.matching(identifier: AccessibilityID.Details.photoTile)
                let upsellButton = app.element(AccessibilityID.Paywall.batchUpsellButton)
                // A tap does not select the Best Shot, so this selects 2 photos after 2 or 3 taps.
                for index in 0 ..< 3 where !upsellButton.exists {
                    tiles.element(boundBy: index).tap()
                    _ = upsellButton.waitForExistence(timeout: 2)
                }
                try app.tapElement(AccessibilityID.Paywall.batchUpsellButton)
                try expectPaywall(in: app, title: "Clean up all selected photos with Pro")
                try app.requireElement(AccessibilityID.Paywall.batchUpsellButton)
            }
        }

        @Test func advancedFilters() async throws {
            try await withStoreKitTestApp(AppLaunch(isEnglish: true)) { app, _ in
                try app.tapElement(AccessibilityID.TabBar.cleanup)
                try app.requireElement(AccessibilityID.Cleanup.clusterCard)
                try app.tapToolbarOverflowButton()
                // iOS 27: a menu item loses its identifier, so the symbol finds it.
                let filterAndSort = app.cells
                    .containing(.image, identifier: "line.3.horizontal.decrease.circle").firstMatch
                try #require(filterAndSort.waitForExistence(timeout: 10))
                filterAndSort.tap()
                try app.tapElement(AccessibilityID.Cleanup.unlockFiltersButton)
                try expectPaywall(in: app, title: "Find the photos that matter faster")
            }
        }

        @Test func reminderSchedule() async throws {
            try await withStoreKitTestApp(AppLaunch(isEnglish: true)) { app, _ in
                try app.tapElement(AccessibilityID.TabBar.settings)
                try app.requireElement(AccessibilityID.Settings.viewPlansButton)
                try #require(app.scrollsDown(to: AccessibilityID.Settings.customizeReminderButton))
                try app.tapElement(AccessibilityID.Settings.customizeReminderButton)
                try expectPaywall(in: app, title: "Make cleanup fit your schedule")
            }
        }

        /// The Scanner offers Pro once, after the first scan that finds groups. It needs the
        /// answer of the store, that Pro is off, before the scan ends. Settings shows the
        /// plans when the store answers. Its answer about Pro can come a moment later, so the
        /// scan is a slow one.
        @Test func offerAfterTheFirstScan() async throws {
            let launch = AppLaunch(
                fakeLibrary: "oneCluster",
                isEnglish: true,
                extraArguments: ["-AlikeFakePremiumFromStore", "YES", "-AlikeFakeSlowScan", "YES"]
            )
            try await withStoreKitTestApp(launch) { app, _ in
                try app.tapElement(AccessibilityID.TabBar.settings)
                try app.requireElement(AccessibilityID.Settings.viewPlansButton)
                try app.tapElement(AccessibilityID.TabBar.scanner)
                try app.requireElement(AccessibilityID.Scanner.openCleanupButton)
                #expect(!app.element(AccessibilityID.Scanner.premiumOfferButton).exists)
                try app.tapElement(AccessibilityID.Scanner.scanButton)
                try app.requireElement(AccessibilityID.Scanner.premiumOfferButton)
                try app.tapElement(AccessibilityID.Scanner.premiumOfferButton)
                try expectPaywall(in: app, title: "You found your first cleanup opportunities")
                #expect(!app.element(AccessibilityID.Scanner.premiumOfferButton).exists)
            }
        }

        /// The paywall is open and can sell, and it closes.
        private func expectPaywall(
            in app: XCUIApplication,
            title: String,
            sourceLocation: SourceLocation = #_sourceLocation
        ) throws {
            let hero = try app.requireElement(AccessibilityID.Paywall.hero, sourceLocation: sourceLocation)
            #expect(hero.label.hasPrefix(title), "The paywall is for another feature", sourceLocation: sourceLocation)
            try app.requireElement(AccessibilityID.Paywall.yearlyPlan, sourceLocation: sourceLocation)
            #expect(app.element(AccessibilityID.Paywall.purchaseButton).isEnabled, sourceLocation: sourceLocation)
            try app.closePaywall(sourceLocation: sourceLocation)
        }
    }
}
