import Testing
import XCUIAutomation

extension UITests {
    @MainActor struct ScannerTests {
        @Test func reviewButtonOpensCleanup() async throws {
            try await withLaunchedApp(AppLaunch(fakeLibrary: "oneCluster")) { app in
                try app.requireElement(AccessibilityID.Scanner.openCleanupButton, timeout: 30)
                try app.tapElement(AccessibilityID.Scanner.openCleanupButton)
                try app.requireElement(AccessibilityID.Cleanup.clusterCard)
            }
        }

        /// With no free scans left, the scan button opens the paywall and starts no scan.
        @Test func scanWithoutFreeScansOpensThePaywall() async throws {
            try await withLaunchedApp(AppLaunch(fakeLibrary: "freeScanLimitReached")) { app in
                // This button shows that the groups are loaded. Before that, the scan button
                // is in its place, and it moves down after the load.
                try app.requireElement(AccessibilityID.Scanner.openCleanupButton, timeout: 30)
                try app.tapElement(AccessibilityID.Scanner.scanButton)
                try app.requireElement(AccessibilityID.Paywall.purchaseButton)
                try app.tapElement(AccessibilityID.Paywall.closeButton)
                try app.requireElement(AccessibilityID.Scanner.scanButton)
            }
        }
    }
}
