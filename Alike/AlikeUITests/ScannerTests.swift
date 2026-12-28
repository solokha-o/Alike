import Testing
import XCUIAutomation

extension UITests {
    @MainActor struct ScannerTests {
        /// One setting at a time, and each test checks that its setting is active.
        enum Appearance: CaseIterable {
            case standard
            case xxxLargeText
            case arabic
            case dark
        }

        @Test func reviewButtonOpensCleanup() async throws {
            try await withLaunchedApp(AppLaunch(fakeLibrary: "oneCluster")) { app in
                try app.requireElement(AccessibilityID.Scanner.openCleanupButton, timeout: 30)
                try app.tapElement(AccessibilityID.Scanner.openCleanupButton)
                try app.requireElement(AccessibilityID.Cleanup.clusterCard)
            }
        }

        /// The groups are there before the scan too. `FirstLaunchTests` starts without groups.
        @Test(arguments: Appearance.allCases)
        func scanShowsProgressAndLeadsToTheGroups(appearance: Appearance) async throws {
            let launch = AppLaunch(
                usesXXXLargeText: appearance == .xxxLargeText,
                isRightToLeft: appearance == .arabic,
                isDark: appearance == .dark,
                extraArguments: ["-AlikeFakeSlowScan", "YES"]
            )
            try await withLaunchedApp(launch) { app in
                try app.requireElement(AccessibilityID.Scanner.openCleanupButton, timeout: 30)
                try scan(in: app)
                let button = try requireFoundGroups(in: app)
                #expect(
                    try app.backgroundIsDark(besidePhoto: button.frame) == (appearance == .dark),
                    "The appearance is wrong"
                )
                try app.tapElement(AccessibilityID.Scanner.openCleanupButton)
                let card = try app.requireElement(AccessibilityID.Cleanup.clusterCard)
                // The status badge is at the start of the card. Its text is 13 to 15 pt high at the
                // default size, and 20 pt at xxxLarge.
                let status = card.staticTexts.firstMatch
                try #require(status.exists)
                #expect((status.frame.midX > card.frame.midX) == (appearance == .arabic), "The direction is wrong")
                #expect((status.frame.height > 18) == (appearance == .xxxLargeText), "The text size is wrong")
            }
        }

        @Test func scanThatFindsNothingLeadsToTheEmptyState() async throws {
            let launch = AppLaunch(fakeLibrary: "empty", extraArguments: ["-AlikeFakeSlowScan", "YES"])
            try await withLaunchedApp(launch) { app in
                try app.requireElement(AccessibilityID.Scanner.scanButton, timeout: 30)
                try scan(in: app)
                #expect(!app.element(AccessibilityID.Scanner.openCleanupButton).exists)
                try app.tapElement(AccessibilityID.TabBar.cleanup)
                try app.requireElement(AccessibilityID.Cleanup.noOpportunitiesTitle)
                #expect(!app.element(AccessibilityID.Cleanup.clusterCard).exists)
            }
        }

        /// With no free scans left, the scan button opens the paywall and starts no scan.
        @Test func scanWithoutFreeScansOpensThePaywall() async throws {
            let launch = AppLaunch(
                fakeLibrary: "freeScanLimitReached",
                extraArguments: ["-AlikeFakeSlowScan", "YES"]
            )
            try await withLaunchedApp(launch) { app in
                // This button shows that the groups are loaded. Before that, the scan button
                // is in its place, and it moves down after the load.
                try app.requireElement(AccessibilityID.Scanner.openCleanupButton, timeout: 30)
                try app.tapElement(AccessibilityID.Scanner.scanButton)
                // A scan would show its progress for 3 s.
                #expect(!app.element(AccessibilityID.Scanner.scanProgress).waitForExistence(timeout: 2))
                try app.requireElement(AccessibilityID.Paywall.purchaseButton)
                try app.tapElement(AccessibilityID.Paywall.closeButton)
                #expect(app.element(AccessibilityID.Paywall.closeButton).waitForNonExistence(timeout: 10))
                try app.requireElement(AccessibilityID.Scanner.scanButton)
            }
        }

        /// The scenario counts 3 scans in this month, so this is the 4th.
        @Test func premiumScansPastTheFreeLimit() async throws {
            let launch = AppLaunch(
                fakeLibrary: "freeScanLimitReached",
                extraArguments: ["-AlikeFakePremium", "YES", "-AlikeFakeSlowScan", "YES"]
            )
            try await withLaunchedApp(launch) { app in
                try app.requireElement(AccessibilityID.Scanner.openCleanupButton, timeout: 30)
                try scan(in: app)
                #expect(!app.element(AccessibilityID.Paywall.purchaseButton).exists)
                try requireFoundGroups(in: app)
            }
        }

        @Test func guideButtonOpensTheUserGuide() async throws {
            try await withLaunchedApp(AppLaunch(fakeLibrary: "empty")) { app in
                try app.requireElement(AccessibilityID.Scanner.guideButton, timeout: 30)
                try app.tapElement(AccessibilityID.Scanner.guideButton)
                try app.tapElement(AccessibilityID.UserGuide.closeButton)
                #expect(app.element(AccessibilityID.UserGuide.closeButton).waitForNonExistence(timeout: 10))
                try app.requireElement(AccessibilityID.Scanner.scanButton)
            }
        }

        /// Starts a scan and waits for its end. Needs `-AlikeFakeSlowScan YES`: without it the
        /// progress is gone before the test can see it.
        private func scan(in app: XCUIApplication, sourceLocation: SourceLocation = #_sourceLocation) throws {
            try app.tapElement(AccessibilityID.Scanner.scanButton, sourceLocation: sourceLocation)
            let progress = try app.requireElement(AccessibilityID.Scanner.scanProgress, sourceLocation: sourceLocation)
            try #require(
                progress.waitForNonExistence(timeout: 15),
                "The scan did not end",
                sourceLocation: sourceLocation
            )
            try app.requireElement(AccessibilityID.Scanner.scanButton, sourceLocation: sourceLocation)
        }

        /// The Scanner after a scan that found groups. After a failed scan both buttons are there
        /// too, but the scan button, then "Retry", is the first one.
        @discardableResult
        private func requireFoundGroups(
            in app: XCUIApplication,
            sourceLocation: SourceLocation = #_sourceLocation
        ) throws -> XCUIElement {
            let openButton = try app.requireElement(
                AccessibilityID.Scanner.openCleanupButton,
                sourceLocation: sourceLocation
            )
            let scanButton = try app.requireElement(AccessibilityID.Scanner.scanButton, sourceLocation: sourceLocation)
            #expect(
                openButton.frame.minY < scanButton.frame.minY,
                "The scan failed",
                sourceLocation: sourceLocation
            )
            return openButton
        }
    }
}
