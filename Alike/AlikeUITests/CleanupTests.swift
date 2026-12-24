import Testing
import XCUIAutomation

extension UITests {
    @MainActor struct CleanupTests {
        /// Moves every photo of the only group except the Best Shot. 1 photo is not a
        /// group, so the card leaves Cleanup, and the Scanner has nothing to review.
        ///
        /// Only a fake library may run this: its photos stay in the photo library.
        @Test func movedPhotosLeaveTheScreen() async throws {
            let launch = AppLaunch(fakeLibrary: "oneCluster", extraArguments: ["-AlikeFakePremium", "YES"])
            try await withLaunchedApp(launch) { app in
                try app.requireElement(AccessibilityID.Scanner.openCleanupButton, timeout: 30)
                try app.tapElement(AccessibilityID.Scanner.openCleanupButton)
                try app.tapElement(AccessibilityID.Cleanup.clusterCard)

                try app.requireElement(AccessibilityID.Details.photoTile)
                let tiles = app.buttons.matching(identifier: AccessibilityID.Details.photoTile)
                try #require(tiles.count == 4)
                // A tap does not select the Best Shot.
                for index in 0 ..< 4 {
                    tiles.element(boundBy: index).tap()
                }
                try app.tapElement(AccessibilityID.Details.moveButton)
                try app.tapElement(AccessibilityID.Details.confirmMoveButton)

                #expect(app.element(AccessibilityID.Details.photoTile).waitForNonExistence(timeout: 10))
                try app.requireElement(AccessibilityID.Cleanup.list)
                #expect(app.element(AccessibilityID.Cleanup.clusterCard).waitForNonExistence(timeout: 10))

                try app.tapElement(AccessibilityID.TabBar.scanner)
                try app.requireElement(AccessibilityID.Scanner.scanButton)
                #expect(!app.element(AccessibilityID.Scanner.openCleanupButton).exists)
            }
        }
    }
}
