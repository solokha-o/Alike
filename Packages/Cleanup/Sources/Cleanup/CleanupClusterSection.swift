import CleanupWorkspace
import Core
import DesignSystem
import PhotoAnalysis
import Photos
import SwiftUI

struct CleanupClusterSection: View {
    let title: String
    let subtitle: String
    let clusters: [IdentifiedCluster]
    let gridColumns: Int
    let workspace: CleanupWorkspaceModel
    /// The namespace the cluster screen zooms out of; `nil` keeps the standard push.
    var zoomNamespace: Namespace.ID?
    let onOpen: (PhotoCluster) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            HStack {
                Text(title)
                    .font(.appHeadline)
                Text(clusters.count, format: .alikeNumber)
                    .font(.caption.bold())
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .alikeGlassBadge()
                Spacer()
            }

            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)

            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(), spacing: Spacing.small),
                    count: CleanupPresentation.gridColumnCount(gridColumns)
                ),
                spacing: Spacing.small
            ) {
                ForEach(clusters) { identified in
                    let cluster = identified.cluster
                    CleanupClusterCard(
                        cluster: cluster,
                        previewAsset: cluster.bestShotAsset(
                            preferring: workspace.reviewState(for: cluster.id)?.bestShotLocalIdentifier
                        ),
                        status: workspace.reviewStatus(for: cluster.id),
                        resurfacing: workspace.resurfacingState(for: cluster.id),
                        zoomNamespace: zoomNamespace
                    ) {
                        onOpen(cluster)
                    }
                    .id(identified.id)
                    .alikeTransition(.alikeSettle)
                }
            }
            .scrollTargetLayout()
        }
    }
}

private struct CleanupClusterCard: View {
    let cluster: PhotoCluster
    /// The cluster's keeper, so the card previews the photo the review is
    /// keeping instead of whichever asset clustering happened to emit first.
    let previewAsset: PHAsset?
    let status: ClusterReviewStatus
    let resurfacing: ClusterResurfacingState?
    var zoomNamespace: Namespace.ID?
    let open: () -> Void

    @Environment(\.colorScheme) private var colorScheme

#if os(iOS)
    @State private var image: UIImage?
    @State private var imageLoadState = PhotoImageLoadState()
    @State private var imageLoadAttempt = 0
    /// The asset `image` shows. The card keeps its identity when the group's
    /// Best Shot changes, so a kept image must belong to the asset loading now.
    @State private var imageAssetID: String?
#endif

    var body: some View {
        ZStack {
            Button(action: open) {
                ZStack(alignment: .bottomTrailing) {
                    thumbnail
                    Text(cluster.count, format: .alikeNumber)
                        .font(.caption.bold())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(width: 28, height: 28)
                        .alikeGlassBadge(.circle)
                        .padding(6)
                }
                .overlay(alignment: .topLeading) {
                    Label(statusTitle, systemImage: statusIconName)
                        .font(.caption2.bold())
                        .foregroundStyle(statusColor)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(5)
                        .alikeGlassBadge()
                        .padding(5)
                }
                .overlay(alignment: .bottomLeading) {
                    if let resurfacing, resurfacing != .unchanged {
                        Image(systemName: resurfacing == .new ? "sparkles" : "arrow.triangle.2.circlepath")
                            .padding(6)
                            .alikeGlassBadge(.circle)
                            .padding(5)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: CornerRadius.medium))
                .clusterZoomSource(id: cluster.id, in: zoomNamespace)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(clusterAccessibilityLabel))
            .accessibilityHint(Text(CleanupL10n.Main.openThisClusterReviewPhotos))
            .accessibilityIdentifier(AccessibilityID.Cleanup.clusterCard)
#if os(iOS)
            if imageLoadState.phase == .failed {
                PhotoLoadFailureView {
                    imageLoadAttempt += 1
                }
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: CornerRadius.small))
            }
#endif
        }
    }

    @ViewBuilder
    private var thumbnail: some View {
#if os(iOS)
        PhotoThumbnailAspectRatioLayout(aspectRatio: 1) {
            ZStack {
                placeholder

                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .transition(.opacity)
                }
            }
            // The photo fades over the placeholder once, when it first loads.
            .alikeAnimation(.appInteractiveFast, value: image != nil)
        }
        .frame(maxWidth: .infinity)
        .clipped()
        .task(id: imageLoadTaskID) {
            await loadThumbnail()
        }
        // Back online: load the original over the preview.
        .task {
            for await _ in NetworkPathStatus.shared.reconnections() where imageLoadState.isPreviewOnly || imageLoadState.phase == .loading {
                imageLoadAttempt += 1
            }
        }
#else
        PhotoThumbnailAspectRatioLayout(aspectRatio: 1) {
            placeholder
        }
        .frame(maxWidth: .infinity)
#endif
    }

    private var placeholder: some View {
        Rectangle()
            .fill(Color.secondary.opacity(ColorOpacity.placeholderFill))
            .overlay {
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
            }
    }

#if os(iOS)
    private var imageLoadTaskID: String {
        "\(previewAsset?.localIdentifier ?? "missing")#\(imageLoadAttempt)"
    }

    @MainActor
    private func loadThumbnail() async {
        guard let asset = previewAsset else { return }

        // A reload after reconnection keeps the preview on screen until the
        // original replaces it; any other load, or another asset, starts from
        // the placeholder.
        if imageAssetID != asset.localIdentifier
            || (!imageLoadState.isPreviewOnly && imageLoadState.phase != .loading)
        {
            image = nil
            imageAssetID = asset.localIdentifier
        }
        let generation = imageLoadState.begin()
        do {
            let outcome = try await asset.loadImageProgressively(
                targetSize: CGSize(width: 1_000, height: 1_000)
            ) { preview in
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
#endif

    private var statusTitle: String {
        CleanupPresentation.clusterStatusTitle(status)
    }

    private var statusIconName: String {
        CleanupPresentation.clusterStatusIconName(status)
    }

    private var statusColor: Color {
        switch status {
        case .notReviewed:
            colorScheme == .dark ? .primary.opacity(0.85) : .secondary
        case .needsReReview:
            .statusNeedsReview
        case .inReview:
            .statusInReview
        case .reviewed:
            .statusReviewed
        }
    }

    private var clusterAccessibilityLabel: String {
        CleanupPresentation.clusterAccessibilityLabel(
            photoCount: cluster.count,
            status: status,
            resurfacing: resurfacing
        )
    }
}

// Gated like the Cleanup preview: the workspace builds real repositories.
#if DEBUG
#Preview("Cluster Section") {
    CleanupClusterSection(
        title: CleanupL10n.Main.needsReview,
        subtitle: CleanupL10n.Main.newChangedClustersAfterLatest,
        clusters: [],
        gridColumns: 2,
        workspace: CleanupWorkspaceModel(),
        onOpen: { _ in }
    )
    .padding()
}
#endif

#Preview("Cluster Card") {
    CleanupClusterCard(
        cluster: PhotoCluster(assets: []),
        previewAsset: nil,
        status: .needsReReview,
        resurfacing: .new,
        open: {}
    )
    .frame(width: 180)
    .padding()
}

extension View {
    @ViewBuilder
    fileprivate func clusterZoomSource(id: some Hashable, in namespace: Namespace.ID?) -> some View {
        if let namespace {
            alikeZoomSource(id: id, in: namespace)
        } else {
            self
        }
    }
}
