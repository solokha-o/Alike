import Testing
import XCUIAutomation

extension UITests {
    /// Each test opens a screen and finds its elements by `AccessibilityID`. The user
    /// flows have their own suites.
    @MainActor struct IdentifierTests {
        @Test func settings() async throws {
            try await withLaunchedApp { app in
                try app.requireElement(AccessibilityID.Scanner.guideButton, timeout: 30)
                try app.tapElement(AccessibilityID.TabBar.settings)
                try app.requireElement(AccessibilityID.Settings.viewPlansButton)
                // In screen order, because the test only scrolls down.
                for identifier in [
                    AccessibilityID.Settings.restoreButton,
                    AccessibilityID.Settings.languageButton,
                    AccessibilityID.Settings.sensitivityPicker,
                    AccessibilityID.Settings.resetBestShotButton,
                    AccessibilityID.Settings.reminderToggle,
                    AccessibilityID.Settings.customizeReminderButton,
                    AccessibilityID.Settings.guideButton,
                    AccessibilityID.Settings.shareButton,
                    AccessibilityID.Settings.rateButton,
                    AccessibilityID.Settings.contactLink,
                    AccessibilityID.Settings.deleteDataButton,
                    AccessibilityID.Settings.privacyPolicyLink,
                    AccessibilityID.Settings.termsOfUseLink,
                ] {
                    #expect(app.scrollsDown(to: identifier), "\(identifier) is missing")
                }
            }
        }

        /// An identifier must not change with the language or the direction.
        @Test func tabsInArabic() async throws {
            try await withLaunchedApp(AppLaunch(isRightToLeft: true)) { app in
                try app.requireElement(AccessibilityID.Scanner.guideButton, timeout: 30)
                try app.requireElement(AccessibilityID.Scanner.scanButton)
                try app.tapElement(AccessibilityID.TabBar.cleanup)
                try app.requireElement(AccessibilityID.Cleanup.list)
                try app.tapElement(AccessibilityID.TabBar.settings)
                try app.requireElement(AccessibilityID.Settings.viewPlansButton)
                try app.tapElement(AccessibilityID.TabBar.scanner)
                try app.requireElement(AccessibilityID.Scanner.guideButton)
            }
        }

        @Test func cleanup() async throws {
            try await withLaunchedApp { app in
                try app.requireElement(AccessibilityID.Scanner.guideButton, timeout: 30)
                try app.tapElement(AccessibilityID.TabBar.cleanup)
                try app.requireElement(AccessibilityID.Cleanup.clusterCard)
                try app.requireElement(AccessibilityID.Cleanup.rescanButton)

                // iOS 27: a menu item loses its identifier, so the symbol finds it.
                try app.tapElement("TopOverflowBarButtonItem")
                let columns = app.cells.containing(.image, identifier: "square.grid.3x2").firstMatch
                #expect(columns.waitForExistence(timeout: 10))
                let filterAndSort = app.cells
                    .containing(.image, identifier: "line.3.horizontal.decrease.circle").firstMatch
                try #require(filterAndSort.waitForExistence(timeout: 10))
                filterAndSort.tap()

                try app.requireElement(AccessibilityID.Cleanup.sortPicker)
                try app.requireElement(AccessibilityID.Cleanup.unlockFiltersButton)
                try app.requireElement(AccessibilityID.Cleanup.resetButton)
                try app.requireElement(AccessibilityID.Cleanup.doneButton)
            }
        }

        /// Stops at the confirmation: it cancels, and nothing is deleted.
        @Test func details() async throws {
            try await withLaunchedApp { app in
                try app.requireElement(AccessibilityID.Scanner.guideButton, timeout: 30)
                try app.tapElement(AccessibilityID.TabBar.cleanup)
                try app.tapElement(AccessibilityID.Cleanup.clusterCard)

                try app.requireElement(AccessibilityID.Details.moreMenu)
                try app.requireElement(AccessibilityID.Details.reviewedToggle)
                // The Best Shot cannot be selected, so the test taps tiles until one is selected.
                try app.requireElement(AccessibilityID.Details.photoTile)
                let tiles = app.buttons.matching(identifier: AccessibilityID.Details.photoTile)
                #expect(tiles.count > 1)
                let moveButton = app.element(AccessibilityID.Details.moveButton)
                for index in 0 ..< tiles.count where !moveButton.exists {
                    tiles.element(boundBy: index).tap()
                    _ = moveButton.waitForExistence(timeout: 3)
                }

                try app.tapElement(AccessibilityID.Details.moveButton)
                try app.requireElement(AccessibilityID.Details.confirmMoveButton)
                try app.tapElement(AccessibilityID.Details.cancelMoveButton)
                #expect(app.alerts.firstMatch.waitForNonExistence(timeout: 10))
            }
        }

        /// The plan cards are not checked: they need an answer from the App Store.
        @Test func paywall() async throws {
            try await withLaunchedApp { app in
                try app.requireElement(AccessibilityID.Scanner.guideButton, timeout: 30)
                try app.tapElement(AccessibilityID.TabBar.settings)
                try app.tapElement(AccessibilityID.Settings.viewPlansButton)

                try app.requireElement(AccessibilityID.Paywall.purchaseButton)
                try app.requireElement(AccessibilityID.Paywall.restoreButton)
                try app.tapElement(AccessibilityID.Paywall.closeButton)
                #expect(app.element(AccessibilityID.Paywall.closeButton).waitForNonExistence(timeout: 10))
            }
        }

        @Test func welcomeWithoutPhotoAccess() async throws {
            try await withLaunchedApp(AppLaunch(fakeLibrary: "noPhotosAccess")) { app in
                try app.requireElement(AccessibilityID.Welcome.openSettingsButton, timeout: 30)
            }
        }
    }
}
