import Core
import DesignSystem
import SwiftUI
import Testing
@testable import Details

/// Small text needs a contrast of 4.5:1 (WCAG AA).
struct ClusterReviewCardColorsTests {
    private static let statuses: [ClusterReviewStatus] = [.notReviewed, .needsReReview, .inReview, .reviewed]

    @Test(arguments: [ColorScheme.light, .dark])
    func cardTextIsReadable(colorScheme: ColorScheme) {
        let colors = ClusterReviewCardColors(colorScheme: colorScheme)
        // The card color as drawn on the screen background.
        let card = colorScheme == .dark ? Gray(28.0 / 255) : Gray(232.0 / 255)

        for status in Self.statuses {
            #expect(contrast(colors.status(status), on: card, colorScheme) >= 4.5, "\(status)")
        }
        #expect(contrast(colors.selection, on: card, colorScheme) >= 4.5)
        #expect(contrast(colors.secondary, on: card, colorScheme) >= 4.5)
    }

    @Test func whiteTextIsReadableOnTheMoveButton() {
        #expect(contrast(.accentHighContrast, on: Gray(1), .light) >= 4.5)
    }

    // MARK: - Contrast

    private typealias Gray = Double

    private func contrast(_ text: Color, on background: Gray, _ colorScheme: ColorScheme) -> Double {
        var environment = EnvironmentValues()
        environment.colorScheme = colorScheme
        let color = text.resolve(in: environment)
        let opacity = Double(color.opacity)
        let channels = [color.red, color.green, color.blue].map { Double($0) * opacity + background * (1 - opacity) }
        let textLuminance = zip(channels, [0.2126, 0.7152, 0.0722]).map { linear($0) * $1 }.reduce(0, +)
        let backgroundLuminance = linear(background)
        return (max(textLuminance, backgroundLuminance) + 0.05) / (min(textLuminance, backgroundLuminance) + 0.05)
    }

    private func linear(_ channel: Double) -> Double {
        channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }
}
