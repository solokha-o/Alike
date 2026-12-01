import DesignSystem
import SwiftUI

/// `true` when any photo tile below shows only its on-device preview, because
/// the original is in iCloud and could not be downloaded.
struct PreviewOnlyPhotoPreferenceKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

/// Says why some tiles are low quality, so an offline user does not read a
/// preview as a broken app or a privacy problem.
struct ICloudPreviewOnlyNotice: View {
    var body: some View {
        Label {
            Text(DetailsL10n.ClusterDetails.iCloudPreviewOnlyNotice)
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "icloud.slash")
                .accessibilityHidden(true)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.medium)
        .background(
            Color.secondary.opacity(ColorOpacity.placeholderFill),
            in: RoundedRectangle(cornerRadius: CornerRadius.medium)
        )
        .accessibilityElement(children: .combine)
    }
}

/// Whether the notice shows. It latches on, so it does not appear and
/// disappear as lazy grid cells come and go while scrolling. A reconnection
/// releases it: at once if no tile reports a preview, or at the next change
/// to "no preview" once the tiles reload.
struct PreviewOnlyNoticeState: Equatable {
    private(set) var isShown = false
    private var lastReported = false
    private var clearsOnNextFalse = false

    mutating func report(_ isPreviewOnly: Bool) {
        lastReported = isPreviewOnly
        if isPreviewOnly {
            isShown = true
        } else if clearsOnNextFalse {
            isShown = false
            clearsOnNextFalse = false
        }
    }

    mutating func reconnected() {
        if lastReported {
            clearsOnNextFalse = true
        } else {
            isShown = false
        }
    }
}

extension View {
    func tracksPreviewOnlyPhotos(_ state: Binding<PreviewOnlyNoticeState>) -> some View {
        onPreferenceChange(PreviewOnlyPhotoPreferenceKey.self) { isPreviewOnly in
            state.wrappedValue.report(isPreviewOnly)
        }
    }
}
