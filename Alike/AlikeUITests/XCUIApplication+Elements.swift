import Foundation
import Testing
import XCUIAutomation

extension XCUIApplication {
    /// The first element with this identifier, of any type.
    func element(_ identifier: String) -> XCUIElement {
        descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Waits for the element and fails the test when it does not appear. An action on a
    /// missing element would stop the test runner.
    @discardableResult
    func requireElement(
        _ identifier: String,
        timeout: TimeInterval = 10,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> XCUIElement {
        let element = element(identifier)
        try #require(
            element.waitForExistence(timeout: timeout),
            "\(identifier) did not appear",
            sourceLocation: sourceLocation
        )
        return element
    }

    func tapElement(_ identifier: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        try requireElement(identifier, sourceLocation: sourceLocation).tap()
    }

    /// Scrolls down until the element exists. A `Form` creates its rows only near the
    /// visible area.
    func scrollsDown(to identifier: String, maximumSwipes: Int = 6) -> Bool {
        for _ in 0 ..< maximumSwipes {
            if element(identifier).exists { return true }
            swipeUp(velocity: .slow)
        }
        return element(identifier).exists
    }
}
