import DesignSystem
import SwiftUI

/// The Best Shot mark on a photo tile.
///
/// The badge must fit in a tile, and a tile does not grow with the text size. So
/// the text grows up to xxxLarge, and a long title gets a smaller font instead of
/// an ellipsis. VoiceOver reads the title from the tile.
struct BestShotBadge: View {
    let confidence: BestShotConfidence

    var body: some View {
        Label {
            Text(confidence.badgeTitle)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: confidence.badgeSymbolName)
                .foregroundStyle(Color.heroGold)
        }
        .font(.caption.bold())
        .padding(.horizontal, Spacing.xSmall)
        .padding(.vertical, Spacing.xxSmall)
        .background(.regularMaterial, in: Capsule())
        .overlay {
            Capsule()
                .stroke(Color.heroGold.opacity(0.7), lineWidth: 1)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}
