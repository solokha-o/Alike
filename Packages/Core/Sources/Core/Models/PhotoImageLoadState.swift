public enum PhotoImageLoadPhase: Equatable, Sendable {
    case idle
    case loading
    case loaded
    case failed
}

/// The kind of image a progressive load ended with. Platform-neutral, so the
/// load state stays testable without UIKit.
public enum PhotoImageLoadOutcomeKind: Equatable, Sendable {
    case final
    case previewOnly
}

public enum PhotoImageLoadResolution: Equatable, Sendable {
    case loaded
    case failed
    case cancelled
}

/// Guards view-owned image state against completions from cancelled or reused tasks.
public struct PhotoImageLoadState: Equatable, Sendable {
    public private(set) var phase: PhotoImageLoadPhase = .idle
    /// `true` when the load ended with the on-device preview only, because the
    /// full-quality original is in iCloud and could not be downloaded.
    public private(set) var isPreviewOnly = false
    private var generation = 0

    public init() {}

    @discardableResult
    public mutating func begin() -> Int {
        generation += 1
        phase = .loading
        isPreviewOnly = false
        return generation
    }

    /// Whether a result for `generation` may still update the view: a preview
    /// that arrives during the load must not replace a newer load.
    public func accepts(generation: Int) -> Bool {
        generation == self.generation && phase == .loading
    }

    /// Ends the load as loaded, from the outcome of a progressive load.
    @discardableResult
    public mutating func resolve(
        _ outcome: PhotoImageLoadOutcomeKind,
        generation: Int
    ) -> Bool {
        guard resolve(.loaded, generation: generation) else { return false }
        isPreviewOnly = outcome == .previewOnly
        return true
    }

    @discardableResult
    public mutating func resolve(
        _ resolution: PhotoImageLoadResolution,
        generation: Int
    ) -> Bool {
        guard generation == self.generation, phase == .loading else { return false }

        switch resolution {
        case .loaded:
            phase = .loaded
        case .failed:
            phase = .failed
        case .cancelled:
            phase = .idle
        }
        return true
    }
}
