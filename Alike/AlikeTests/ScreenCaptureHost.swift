import DesignSystem
import SwiftUI
import Testing
import UIKit

/// Shows a SwiftUI screen in a real window of the test host and saves it as a PNG.
///
/// Package tests run without `UIApplication`, so a window there draws a blank image.
/// `AlikeTests` runs inside `Alike.app`, which has a window scene, so PhotoKit
/// thumbnails, materials and navigation bars draw as they do for a user.
///
/// `TEST_RUNNER_ALIKE_SCREENSHOT_DIR`, exported in the shell before `xcodebuild`,
/// names the output folder. The capture suite runs only when it is set.
/// The blank check catches an empty window, not a photo that loaded late.
@MainActor
final class ScreenCaptureHost {
    private let window: UIWindow

    init(@ViewBuilder content: () -> some View) throws {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
            "The test host has no window scene"
        )
        window = UIWindow(windowScene: scene)
        // The scene, not the screen: on iPad an iPhone-only app gets an iPhone-shaped window.
        window.frame = scene.coordinateSpace.bounds
        window.windowLevel = .alert + 1
        // Only an explicit style overrides the simulator's appearance, so the
        // baseline flow without the variable draws as before.
        switch ProcessInfo.processInfo.environment["ALIKE_SCREENSHOT_STYLE"] {
        case "dark": window.overrideUserInterfaceStyle = .dark
        case "light": window.overrideUserInterfaceStyle = .light
        default: break
        }
        try #require(
            Self.textSizeIsValid,
            "Unknown TEST_RUNNER_ALIKE_SCREENSHOT_TEXT_SIZE: use large, xxxl, or ax1 to ax5"
        )
        // Only an explicit text size overrides the simulator's setting. The trait
        // reaches SwiftUI text styles and UIKit bars alike.
        if let category = Self.contentSizeCategory {
            window.traitOverrides.preferredContentSizeCategory = category
        }
        // Measured as in the app, so iPad grids get the same column count.
        window.rootViewController = UIHostingController(rootView: content().dsMeasuresPhotoGridWidth())
        window.makeKeyAndVisible()
    }

    /// Checks the scene matches `TEST_RUNNER_ALIKE_SCREENSHOT_ORIENTATION`, so a
    /// capture never lands in the wrong folder. Call it before `init`, which sizes
    /// the window from the scene. iPadOS ignores an app's rotation request, so
    /// rotate the simulator first; the request below only helps on other hosts.
    static func prepareScene() async throws {
        guard ProcessInfo.processInfo.environment["ALIKE_SCREENSHOT_ORIENTATION"] != nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        else { return }
        let wantsLandscape = orientation == "landscape"
        if scene.interfaceOrientation.isLandscape != wantsLandscape {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: wantsLandscape ? .landscapeRight : .portrait))
            try await Task.sleep(for: .seconds(1))
        }
        try #require(
            scene.interfaceOrientation.isLandscape == wantsLandscape,
            "The simulator is not in \(orientation): rotate it before the run"
        )
    }

    /// Lets `.task` loads, PhotoKit thumbnails and entry animations finish.
    func settle(for duration: Duration = .seconds(2)) async throws {
        try await Task.sleep(for: duration)
    }

    /// Draws the window once without keeping the image. The first draw starts
    /// PhotoKit loads that a later draw then shows.
    @discardableResult
    func draw() -> UIImage {
        let bounds = window.bounds
        return UIGraphicsImageRenderer(bounds: bounds).image { _ in
            _ = window.drawHierarchy(in: bounds, afterScreenUpdates: true)
        }
    }

    /// Draws the window, checks it is not blank, and saves it when a folder is set.
    @discardableResult
    func capture(_ name: String) throws -> UIImage {
        let image = draw()
        #expect(Self.distinctColorCount(in: image) >= 4, "\(name) looks blank")
        if let folder = Self.outputFolder {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let data = try #require(image.pngData())
            try data.write(to: folder.appendingPathComponent("\(name).png"))
        }
        return image
    }

    func close() {
        window.isHidden = true
        window.rootViewController = nil
    }

    // MARK: - Output

    /// `<dir>/<device>/`, where `<device>` is `ipad-11`, `ipad-13` or `iphone`.
    nonisolated static var outputFolder: URL? {
        guard let path = ProcessInfo.processInfo.environment["ALIKE_SCREENSHOT_DIR"], !path.isEmpty else {
            return nil
        }
        return URL(fileURLWithPath: path).appendingPathComponent(folderName, isDirectory: true)
    }

    /// `ipad-11` for the baseline; `ipad-11-landscape-dark` when an orientation or
    /// a style is set.
    nonisolated static var folderName: String {
        let environment = ProcessInfo.processInfo.environment
        guard environment["ALIKE_SCREENSHOT_ORIENTATION"] != nil || environment["ALIKE_SCREENSHOT_STYLE"] != nil
        else { return deviceSlug + textSizeSuffix }
        return "\(deviceSlug)-\(orientation)-\(style)" + textSizeSuffix
    }

    /// `-xxxl` when `ALIKE_SCREENSHOT_TEXT_SIZE` is set, so a text-size run never
    /// overwrites the default-size captures.
    nonisolated static var textSizeSuffix: String {
        guard let textSize, contentSizeCategory != nil else { return "" }
        return "-\(textSize)"
    }

    /// The value of `ALIKE_SCREENSHOT_TEXT_SIZE`: `large` (the iOS default),
    /// `xxxl`, or `ax1` to `ax5`. `nil` when not set.
    nonisolated static var textSize: String? {
        ProcessInfo.processInfo.environment["ALIKE_SCREENSHOT_TEXT_SIZE"]?.lowercased()
    }

    /// False for a set but unknown value, such as `xxl` or an empty string, which
    /// would otherwise draw at the simulator's size into the default folder.
    nonisolated static var textSizeIsValid: Bool {
        textSize == nil || contentSizeCategory != nil
    }

    nonisolated static var contentSizeCategory: UIContentSizeCategory? {
        textSize.flatMap(contentSizeCategory(for:))
    }

    /// Maps a `TEST_RUNNER_ALIKE_SCREENSHOT_TEXT_SIZE` value to a size category.
    nonisolated static func contentSizeCategory(for value: String) -> UIContentSizeCategory? {
        switch value {
        case "large": .large
        case "xxxl": .extraExtraExtraLarge
        case "ax1": .accessibilityMedium
        case "ax2": .accessibilityLarge
        case "ax3": .accessibilityExtraLarge
        case "ax4": .accessibilityExtraExtraLarge
        case "ax5": .accessibilityExtraExtraExtraLarge
        default: nil
        }
    }

    /// `portrait` (default) or `landscape`.
    nonisolated static var orientation: String {
        ProcessInfo.processInfo.environment["ALIKE_SCREENSHOT_ORIENTATION"] ?? "portrait"
    }

    /// `light` (default) or `dark`.
    nonisolated static var style: String {
        ProcessInfo.processInfo.environment["ALIKE_SCREENSHOT_STYLE"] ?? "light"
    }

    nonisolated static var deviceSlug: String {
        let name = ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? ""
        if name.contains("(A16)") { return "ipad-a16" }
        if name.contains("Air 13-inch") { return "ipad-air-13" }
        if name.contains("13-inch") { return "ipad-13" }
        if name.contains("11-inch") { return "ipad-11" }
        return name.localizedCaseInsensitiveContains("iPad") ? "ipad" : "iphone"
    }

    /// Distinct colours in a 24 x 24 thumbnail. A blank draw has 1 or 2.
    nonisolated static func distinctColorCount(in image: UIImage) -> Int {
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let cgImage = image.cgImage,
              let context = CGContext(
                  data: &pixels,
                  width: side,
                  height: side,
                  bitsPerComponent: 8,
                  bytesPerRow: side * 4,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return 0 }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
        var colors = Set<UInt32>()
        for index in stride(from: 0, to: pixels.count, by: 4) {
            colors.insert(
                UInt32(pixels[index]) << 16 | UInt32(pixels[index + 1]) << 8 | UInt32(pixels[index + 2])
            )
        }
        return colors.count
    }
}
