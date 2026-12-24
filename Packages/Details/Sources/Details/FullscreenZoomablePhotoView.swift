import Core
import DesignSystem
import Photos
import SwiftUI

#if os(iOS)

/// Paging fullscreen photo viewer shared by Similar Photos and category cleanup.
struct FullscreenPhotoPagerView: View {
    let assets: [PHAsset]
    /// Reports the photo on screen, so the zoom back lands on its thumbnail.
    private let onCurrentAssetChange: (String) -> Void
    @State private var currentIndex: Int
    @Environment(\.dismiss) private var dismiss

    init(assets: [PHAsset], selectedIndex: Int, onCurrentAssetChange: @escaping (String) -> Void = { _ in }) {
        self.assets = assets
        self.onCurrentAssetChange = onCurrentAssetChange
        _currentIndex = State(initialValue: selectedIndex)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()

            TabView(selection: $currentIndex) {
                ForEach(assets.indices, id: \.self) { index in
                    FullscreenZoomablePhotoView(asset: assets[index])
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .automatic))
            .onChange(of: currentIndex) { _, index in
                guard assets.indices.contains(index) else { return }
                onCurrentAssetChange(assets[index].localIdentifier)
            }

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundColor(.white.opacity(0.9))
                    .padding()
            }
            .accessibilityLabel(Text(DetailsL10n.Common.close))
            .accessibilityIdentifier(AccessibilityID.Details.pagerCloseButton)
        }
    }
}

/// Zoomable fullscreen photo shared by the Similar Photos and category cleanup pagers.
struct FullscreenZoomablePhotoView: View {
    let asset: PHAsset
    /// Shown in place of the asset's own image while it is set — how the
    /// enhancement preview reuses this viewer, zoom and pan included. The
    /// asset keeps loading underneath, so comparing is instant.
    var overrideImage: CGImage?

    @Environment(\.displayScale) private var displayScale

    @State private var image: UIImage?
    @State private var imageLoadState = PhotoImageLoadState()
    @State private var imageLoadAttempt = 0
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    private let minScale: CGFloat = 1.0
    private let maxScale: CGFloat = 4.0

    var body: some View {
        GeometryReader { proxy in
            let targetSize = PhotoFullscreenImageSizePolicy.targetSize(
                viewportSize: proxy.size,
                displayScale: displayScale,
                maximumZoomScale: maxScale
            )

            ZStack {
                if let overrideImage {
                    Image(decorative: overrideImage, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .scaleEffect(scale)
                        .offset(offset)
                        .gesture(zoomGesture)
                        .gesture(
                            panGesture(in: proxy.size),
                            including: scale > 1 ? .all : .subviews
                        )
                        .accessibilityLabel(Text(DetailsL10n.ClusterDetails.enhancementPreviewTitle))
                } else if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .scaleEffect(scale)
                        .offset(offset)
                        .gesture(zoomGesture)
                        .gesture(
                            panGesture(in: proxy.size),
                            including: scale > 1 ? .all : .subviews
                        )
                        .accessibilityLabel(Text(DetailsL10n.Common.photoPreview))
                        .overlay(alignment: .bottom) {
                            previewStatusOverlay
                        }
                        .transition(.opacity)
                } else if imageLoadState.phase == .failed {
                    FullscreenPhotoLoadFailureView {
                        imageLoadAttempt += 1
                    }
                } else {
                    ProgressView()
                        .tint(.white)
                        .accessibilityLabel(Text(DetailsL10n.Common.loadingPhotoPreview))
                }
            }
            // The spinner hands over to the photo with a short fade, once.
            .alikeAnimation(.appInteractiveFast, value: image != nil)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
            .task(id: imageLoadTaskID(for: targetSize)) {
                await loadImage(targetSize: targetSize)
            }
            // Back online: load the original over the preview.
            .task {
                for await _ in NetworkPathStatus.shared.reconnections() where imageLoadState.isPreviewOnly || imageLoadState.phase == .loading {
                    imageLoadAttempt += 1
                }
            }
            // On iPad a rotation or a Split View resize shrinks the viewport
            // under a zoomed photo; only a drag clamps, so clamp here too.
            .onChange(of: proxy.size) { _, newSize in
                offset = ZoomingHelpers.clampedOffset(offset, in: newSize, scale: scale)
                lastOffset = offset
            }
        }
    }

    /// Rebuilds the load when the asset, its edit, the requested size, or a
    /// manual retry changes. The modification date is what the thumbnail cache
    /// is keyed on, so an asset re-read after an edit has to re-run the load.
    private func imageLoadTaskID(for targetSize: CGSize) -> String {
        """
        \(asset.localIdentifier)#\(asset.modificationDate?.timeIntervalSinceReferenceDate ?? 0)\
        #\(Int(targetSize.width))x\(Int(targetSize.height))#\(imageLoadAttempt)
        """
    }

    /// A preview can be on screen before the original: say so, so nobody
    /// judges sharpness on it. Offline, the retry loads the original later.
    @ViewBuilder
    private var previewStatusOverlay: some View {
        if imageLoadState.isPreviewOnly {
            FullscreenPreviewOnlyNotice {
                imageLoadAttempt += 1
            }
        } else if imageLoadState.phase == .loading {
            ProgressView()
                .tint(.white)
                .padding(Spacing.medium)
                .accessibilityLabel(Text(DetailsL10n.Common.loadingPhotoPreview))
        }
    }

    @MainActor
    private func loadImage(targetSize: CGSize) async {
        // A reload after reconnection keeps the preview on screen until the
        // original replaces it; any other load starts from the placeholder.
        if !imageLoadState.isPreviewOnly, imageLoadState.phase != .loading {
            image = nil
        }
        let generation = imageLoadState.begin()
        do {
            let outcome = try await asset.loadImageProgressively(targetSize: targetSize) { preview in
                guard imageLoadState.accepts(generation: generation) else { return }
                image = preview
            }
            guard imageLoadState.resolve(outcome.kind, generation: generation) else { return }
            image = outcome.image
        } catch is CancellationError {
            imageLoadState.resolve(.cancelled, generation: generation)
        } catch {
            imageLoadState.resolve(.failed, generation: generation)
        }
    }

    private var zoomGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                let delta = value / lastScale
                lastScale = value
                let newScale = scale * delta
                scale = min(max(newScale, minScale), maxScale)
            }
            .onEnded { _ in
                lastScale = 1.0
                if scale <= minScale {
                    withAnimation(.easeOut(duration: 0.2)) {
                        scale = minScale
                        offset = .zero
                        lastOffset = .zero
                    }
                }
            }
    }

    private func panGesture(in size: CGSize) -> some Gesture {
        DragGesture()
            .onChanged { value in
                guard scale > 1 else { return }
                let proposed = CGSize(
                    width: lastOffset.width + value.translation.width,
                    height: lastOffset.height + value.translation.height
                )
                offset = ZoomingHelpers.clampedOffset(proposed, in: size, scale: scale)
            }
            .onEnded { _ in
                guard scale > 1 else {
                    offset = .zero
                    lastOffset = .zero
                    return
                }
                lastOffset = offset
            }
    }
}

/// Shown over a preview when the original is in iCloud and was not downloaded.
struct FullscreenPreviewOnlyNotice: View {
    let retry: () -> Void

    var body: some View {
        HStack(spacing: Spacing.small) {
            Label(DetailsL10n.FullscreenZoomablePhoto.previewOnlyOriginalInICloud, systemImage: "icloud.slash")
                .font(.footnote)

            Button(action: retry) {
                Label(DetailsL10n.FullscreenZoomablePhoto.retry, systemImage: "arrow.clockwise")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.bordered)
            .tint(.white)
            .accessibilityLabel(Text(DetailsL10n.FullscreenZoomablePhoto.retry))
            .accessibilityHint(Text(DetailsL10n.FullscreenZoomablePhoto.tryLoadingThePhotoAgain))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, Spacing.medium)
        .padding(.vertical, Spacing.small)
        .background(.black.opacity(0.6), in: Capsule())
        .padding(Spacing.medium)
        .accessibilityElement(children: .contain)
    }
}

/// Retry affordance for the black fullscreen pager, styled for a dark background regardless of
/// the system color scheme.
struct FullscreenPhotoLoadFailureView: View {
    let retry: () -> Void

    var body: some View {
        VStack(spacing: Spacing.small) {
            Image(systemName: "icloud.slash")
                .font(.largeTitle)
                .accessibilityHidden(true)

            Text(DetailsL10n.Common.photoPreviewUnavailable)
                .font(.callout)
                .multilineTextAlignment(.center)

            Button(action: retry) {
                Label(DetailsL10n.FullscreenZoomablePhoto.retry, systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .tint(.white)
            .accessibilityHint(Text(DetailsL10n.FullscreenZoomablePhoto.tryLoadingThePhotoAgain))
        }
        .foregroundStyle(.white.opacity(0.9))
        .padding(Spacing.medium)
        .accessibilityElement(children: .contain)
    }
}

extension View {
    /// The pager zooms out of the thumbnail of the photo on screen and back into
    /// it, so the person sees where the photo lives in the grid.
    func photoPagerTransition(assetID: String, in namespace: Namespace.ID) -> some View {
        alikeZoomTransition(sourceID: assetID, in: namespace)
    }
}

#endif
