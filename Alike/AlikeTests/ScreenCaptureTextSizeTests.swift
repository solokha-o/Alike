import Testing
import UIKit

/// The text-size values of the capture suite. A broken value would draw at the
/// simulator's size into the default folder and overwrite the baseline.
struct ScreenCaptureTextSizeTests {
    @Test(arguments: [
        ("large", UIContentSizeCategory.large),
        ("xxxl", .extraExtraExtraLarge),
        ("ax1", .accessibilityMedium),
        ("ax2", .accessibilityLarge),
        ("ax3", .accessibilityExtraLarge),
        ("ax4", .accessibilityExtraExtraLarge),
        ("ax5", .accessibilityExtraExtraExtraLarge),
    ])
    func knownValueMapsToCategory(value: String, category: UIContentSizeCategory) {
        #expect(ScreenCaptureHost.contentSizeCategory(for: value) == category)
    }

    @Test(arguments: ["", "xxl", "XXXL", "ax6"])
    func unknownValueHasNoCategory(value: String) {
        #expect(ScreenCaptureHost.contentSizeCategory(for: value) == nil)
    }
}
