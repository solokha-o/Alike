import Cleanup
import Foundation
import Scanner
import Testing
import WidgetSupport
@testable import Alike

/// A "Next step" card on tab 1 must land where the widget link of the same name lands
/// (Notion card «Поради про галерею та очищення на першій табі», acceptance 7).
@MainActor
struct ScannerNextStepRoutingTests {
    @Test(arguments: [
        (ScannerNextStepRoute.resumeReview, "alike://resume"),
        (.similarPhotos, "alike://similar"),
        (.screenshots, "alike://screenshots"),
        (.blurredPhotos, "alike://blurred"),
    ])
    func testCardRouteMatchesWidgetLink(route: ScannerNextStepRoute, link: String) throws {
        let fromCard = TabManager()
        fromCard.follow(WidgetDestination(nextStep: route))

        let url = try #require(URL(string: link))
        let fromWidget = TabManager()
        fromWidget.follow(try #require(WidgetDestination(url: url)))

        #expect(fromCard.selectedTab == .cleanup)
        #expect(fromCard.selectedTab == fromWidget.selectedTab)
        #expect(fromCard.pendingCleanupEntry == fromWidget.pendingCleanupEntry)
        #expect(fromCard.pendingCleanupEntry != nil)
        #expect(!fromCard.shouldStartScan)
    }
}
