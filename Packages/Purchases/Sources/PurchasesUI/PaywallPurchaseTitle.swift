import DesignSystem
import SwiftUI

/// The title of the paywall's purchase button. A long title wraps at large text
/// sizes instead of truncating.
struct PaywallPurchaseTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.appHeadline)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .contentTransition(.opacity)
    }
}
