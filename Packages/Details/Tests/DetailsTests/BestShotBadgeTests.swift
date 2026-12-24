import SwiftUI
import Testing
@testable import Details

/// The badge must fit in a photo tile with its whole title.
@MainActor
struct BestShotBadgeTests {
    /// Narrower than the space in a tile on a 393 pt wide iPhone, which is about 162 pt.
    private static let availableWidth: CGFloat = 148

    @Test func textStopsGrowingAtXXXLarge() {
        let large = height(of: "Best Shot", at: .large)
        let xxxLarge = height(of: "Best Shot", at: .xxxLarge)

        #expect(xxxLarge > large)
        #expect(height(of: "Best Shot", at: .accessibility1) == xxxLarge)
        #expect(height(of: "Best Shot", at: .accessibility5) == xxxLarge)
    }

    /// A title that does not fit in 2 lines gets a smaller font, so its badge is lower than one
    /// with 2 full-size lines. With an ellipsis instead, both badges have the same height.
    @Test(arguments: ["Wahrscheinlich die beste", "Prawdopodobnie najlepsze", "Probablemente la mejor"])
    func longTitleGetsASmallerFontInsteadOfAnEllipsis(title: String) {
        let oneLine = height(of: "Best Shot", at: .xxxLarge)
        let twoLines = height(of: "Meilleure photo", at: .xxxLarge)
        let long = height(of: title, at: .xxxLarge)

        #expect(twoLines > oneLine)
        #expect(long > oneLine)
        #expect(long < twoLines)
    }

    private func height(of title: String, at size: DynamicTypeSize) -> CGFloat {
        ClusterReviewSummaryCardLayoutTests.fittingHeight(
            of: BestShotBadge(title: title, symbolName: "star.leadinghalf.filled")
                .environment(\.dynamicTypeSize, size),
            width: Self.availableWidth
        )
    }
}
