import Foundation
import StoreKitTest
import Testing
import XCUIAutomation

extension UITests {
    /// One setting at a time, and each test checks that its setting is active.
    enum Appearance: CaseIterable {
        case standard
        case xxxLargeText
        case arabic
        case dark
    }
}

/// Launches the app with the products of `Alike.storekit`, never of the App Store.
///
/// A `SKTestSession` of the test process also controls StoreKit in the app. Its purchases
/// and simulated errors stay on the simulator after the test, so they are cleared at the
/// end too: with Pro active, the next test would find no paywall.
///
/// Set a simulated error, or buy a product before the launch, in `prepare`.
///
/// The file is read from the source tree, which a real iPhone does not have: there the
/// test fails before the app starts.
@MainActor
func withStoreKitTestApp(
    _ launch: AppLaunch = AppLaunch(),
    sourceLocation: SourceLocation = #_sourceLocation,
    prepare: @MainActor (SKTestSession) async throws -> Void = { _ in },
    _ body: @MainActor (XCUIApplication, SKTestSession) async throws -> Void
) async throws {
    let configuration = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Configuration/Alike.storekit")
    let session = try SKTestSession(contentsOf: configuration)
    func reset() {
        session.resetToDefaultState()
        session.clearTransactions()
    }
    reset()
    defer { reset() }
    // With dialogs, a purchase asks to sign in to an Apple Account, and a test must not.
    session.disableDialogs = true

    try await prepare(session)
    try await withLaunchedApp(launch, sourceLocation: sourceLocation) { app in
        try app.requireElement(AccessibilityID.Scanner.guideButton, timeout: 30, sourceLocation: sourceLocation)
        try await body(app, session)
    }
}

/// Opens the paywall from Settings. The plans are loaded when `body` starts, and
/// `appearance` is active.
@MainActor
func withPaywall(
    appearance: UITests.Appearance = .standard,
    extraArguments: [String] = [],
    sourceLocation: SourceLocation = #_sourceLocation,
    prepare: @MainActor (SKTestSession) async throws -> Void = { _ in },
    _ body: @MainActor (XCUIApplication, SKTestSession) async throws -> Void
) async throws {
    let launch = AppLaunch(
        usesXXXLargeText: appearance == .xxxLargeText,
        isRightToLeft: appearance == .arabic,
        isDark: appearance == .dark,
        extraArguments: extraArguments
    )
    try await withStoreKitTestApp(launch, sourceLocation: sourceLocation, prepare: prepare) { app, session in
        try app.tapElement(AccessibilityID.TabBar.settings, sourceLocation: sourceLocation)
        try app.tapElement(AccessibilityID.Settings.viewPlansButton, sourceLocation: sourceLocation)
        let card = try app.requireElement(AccessibilityID.Paywall.yearlyPlan, sourceLocation: sourceLocation)
        try requireActive(appearance, in: app, card: card, sourceLocation: sourceLocation)
        try await body(app, session)
    }
}

/// Without this check, a test of a setting that is not active would pass and prove nothing.
@MainActor
private func requireActive(
    _ appearance: UITests.Appearance,
    in app: XCUIApplication,
    card: XCUIElement,
    sourceLocation: SourceLocation
) throws {
    let price = card.staticTexts["$34.99"].frame
    try #require(
        (price.midX > card.frame.midX) == (appearance == .arabic),
        "The direction is wrong, the price is at \(price)",
        sourceLocation: sourceLocation
    )
    // 24 to 26 pt high at the default size, and 31 pt at xxxLarge.
    try #require(
        (price.height > 28) == (appearance == .xxxLargeText),
        "The text size is wrong, the price is \(price.height) pt high",
        sourceLocation: sourceLocation
    )
    let purchaseButton = app.element(AccessibilityID.Paywall.purchaseButton).frame
    try #require(
        app.backgroundIsDark(besidePhoto: purchaseButton) == (appearance == .dark),
        "The appearance is wrong, the device has \(XCUIDevice.shared.appearance.rawValue)",
        sourceLocation: sourceLocation
    )
}

extension XCUIApplication {
    func closePaywall(sourceLocation: SourceLocation = #_sourceLocation) throws {
        try tapElement(AccessibilityID.Paywall.closeButton, sourceLocation: sourceLocation)
        #expect(
            element(AccessibilityID.Paywall.closeButton).waitForNonExistence(timeout: 10),
            "The paywall did not close",
            sourceLocation: sourceLocation
        )
    }

    /// Moves a plan card or a text of the paywall fully between the navigation bar and the purchase bar.
    ///
    /// A bar over the center of the card takes the tap, or makes XCUITest scroll again
    /// before the tap and put the card under the other bar. A swipe goes a different
    /// distance each time, so this drags by the distance that is missing.
    ///
    /// The drag is slow, because at the default speed the scroll often goes on after it,
    /// also with a hold at the end. On iPhone Duo that was up to 186 points, more than the
    /// room around the card, so the card went from under one bar to under the other.
    func scrollClearOfPaywallBars(
        _ element: XCUIElement,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let purchaseButton = try requireElement(
            AccessibilityID.Paywall.purchaseButton,
            sourceLocation: sourceLocation
        )
        // Read again for each check, because the sheet can still move.
        func freeArea() -> ClosedRange<CGFloat> {
            // The bar of Settings is still in the tree, and nothing tells the two bars apart on
            // every iPhone. The lowest edge is clear of both.
            let top = navigationBars.allElementsBoundByIndex.map(\.frame.maxY).max() ?? 0
            // The purchase bar has no element. It starts above its button, by less than half a button.
            let button = purchaseButton.frame
            return top ... max(top, button.minY - button.height / 2)
        }
        func isClear() -> Bool {
            let area = freeArea()
            return element.frame.minY >= area.lowerBound && element.frame.maxY <= area.upperBound
        }

        try #require(navigationBars.firstMatch.exists, "No navigation bar", sourceLocation: sourceLocation)
        for _ in 0 ..< 5 where !isClear() {
            let area = freeArea()
            let middle = (area.lowerBound + area.upperBound) / 2
            // One drag stays inside the free area, so a card far away needs more of them.
            let longestDrag = (area.upperBound - area.lowerBound) * 0.8
            let distance = min(max(element.frame.midY - middle, -longestDrag), longestDrag)
            let center = coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: element.frame.midX, dy: middle))
            center.withOffset(CGVector(dx: 0, dy: distance / 2)).press(
                forDuration: 0.05,
                thenDragTo: center.withOffset(CGVector(dx: 0, dy: -distance / 2)),
                withVelocity: .slow,
                thenHoldForDuration: 0.2
            )
        }
        try #require(
            isClear(),
            "The element at \(element.frame) is not in the free area between the bars, y \(freeArea())",
            sourceLocation: sourceLocation
        )
    }
}

extension XCUIElementQuery {
    var allLabels: [String] { allElementsBoundByIndex.map(\.label) }
}
