import CoreGraphics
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
        // `waitForExistence` takes at least 1 s, also when the element is already there.
        try #require(
            element.exists || element.waitForExistence(timeout: timeout),
            "\(identifier) did not appear",
            sourceLocation: sourceLocation
        )
        return element
    }

    func tapElement(_ identifier: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        try requireElement(identifier, sourceLocation: sourceLocation).tap()
    }

    /// Taps the system "More" button of the toolbar. iOS names it by its place: iPhone Duo
    /// shows the toolbar at the side, and the button is a "bottom" one there.
    func tapToolbarOverflowButton(sourceLocation: SourceLocation = #_sourceLocation) throws {
        let identifiers = ["TopOverflowBarButtonItem", "BottomOverflowBarButtonItem"]
        let button = buttons.matching(NSPredicate(format: "identifier IN %@", identifiers)).firstMatch
        try #require(
            button.waitForExistence(timeout: 10),
            "The toolbar overflow button did not appear",
            sourceLocation: sourceLocation
        )
        button.tap()
    }

    /// Cancels a `confirmationDialog` with a tap outside it. iOS 27 shows the dialog as a
    /// popover, and that has no Cancel button.
    func dismissConfirmationDialog(sourceLocation: SourceLocation = #_sourceLocation) throws {
        let outside = element("PopoverDismissRegion")
        try #require(
            outside.waitForExistence(timeout: 10),
            "The confirmation dialog is not a popover",
            sourceLocation: sourceLocation
        )
        // The left edge, because the popover can cover the center.
        outside.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).tap()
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

    /// Reads the color of the left screen edge next to a photo, where nothing covers the
    /// background. A Dark Mode test needs this: sometimes the setting has no effect in the app.
    func backgroundIsDark(besidePhoto photo: CGRect) throws -> Bool {
        let screenshot = try #require(screenshot().image.cgImage)
        let scale = CGFloat(screenshot.width) / frame.width
        let edge = CGRect(x: 2, y: photo.minY, width: 4, height: photo.height)
            .applying(CGAffineTransform(scaleX: scale, y: scale))
        let background = try #require(screenshot.cropping(to: edge))

        // One gray pixel holds the average color.
        var gray: UInt8 = 0
        try withUnsafeMutableBytes(of: &gray) { pixel in
            let context = try #require(CGContext(
                data: pixel.baseAddress,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 1,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ))
            context.draw(background, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return gray < 128
    }
}
