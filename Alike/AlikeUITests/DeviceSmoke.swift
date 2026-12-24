import Testing
import XCUIAutomation

extension UITests {
    /// The suite that `tools/device-smoke` runs on a real iPhone. It also runs on the
    /// simulator with the other suites.
    ///
    /// The iPhone holds the owner's photos and app data, so a test here only reads: it
    /// uses the fake library, and it never moves or deletes a photo, resets Best Shot,
    /// or deletes data.
    ///
    /// Add a new test to `DEVICE_SMOKE_TESTS` in `tools/local_ci.sh` too: the script runs
    /// each test alone.
    @MainActor struct DeviceSmoke {
        @Test func opensEveryTab() async throws {
            try await withLaunchedApp { app in
                try app.requireElement(AccessibilityID.Scanner.guideButton, timeout: 30)
                try app.tapElement(AccessibilityID.TabBar.cleanup)
                try app.requireElement(AccessibilityID.Cleanup.list)
                try app.tapElement(AccessibilityID.TabBar.settings)
                try app.requireElement(AccessibilityID.Settings.viewPlansButton)
                try app.tapElement(AccessibilityID.TabBar.scanner)
                try app.requireElement(AccessibilityID.Scanner.guideButton)
            }
        }

        /// Select and Keep of the group review. Both change only the selection, which a fake
        /// library keeps in memory.
        @Test func swipeSelectsAPhotoAndKeepsIt() async throws {
            try await ClusterReviewTests().swipeSelectsAPhotoAndKeepsIt()
        }
    }
}
