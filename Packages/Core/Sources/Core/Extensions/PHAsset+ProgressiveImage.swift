import Foundation
import os
import Photos

#if canImport(UIKit)
import UIKit

/// What a progressive photo load ended with.
public enum PhotoImageLoadOutcome: Sendable {
    /// The image at the requested quality.
    case final(UIImage)
    /// Only the on-device preview: the full-quality original is in iCloud and
    /// could not be downloaded (no network, or the download timed out).
    case previewOnly(UIImage)

    public var image: UIImage {
        switch self {
        case .final(let image), .previewOnly(let image):
            image
        }
    }

    public var kind: PhotoImageLoadOutcomeKind {
        switch self {
        case .final: .final
        case .previewOnly: .previewOnly
        }
    }
}

extension PHAsset {
    /// Loads the image in two steps, so a photo stored only in iCloud still
    /// shows something without a network connection.
    ///
    /// 1. The on-device image, with network access off. If it is already at
    ///    full quality, the load ends here.
    /// 2. Otherwise `onPreview` gets the on-device preview at once, and PhotoKit
    ///    downloads the original. If that fails, the result is `.previewOnly`.
    ///
    /// Alike itself makes no network request: only PhotoKit downloads from
    /// iCloud Photos. Only a `.final` image enters `PhotoImageCache`.
    @MainActor
    public func loadImageProgressively(
        targetSize: CGSize,
        onPreview: @MainActor (UIImage) -> Void = { _ in }
    ) async throws -> PhotoImageLoadOutcome {
        guard PhotoImageRequestSizePolicy.isValid(targetSize) else {
            throw PhotoImageRequestError.invalidTargetSize
        }
        let loader = ProgressivePhotoImageLoader(
            requester: PhotoKitAssetImageRequester(asset: self, manager: .default()),
            cacheKey: PhotoImageCacheKey(
                assetIdentifier: localIdentifier,
                modificationDate: modificationDate,
                targetSize: targetSize
            ),
            cache: .shared
        )
        return try await loader.load(targetSize: targetSize, onPreview: onPreview)
    }
}

/// One PhotoKit image request for one asset. The seam lets tests replace
/// PhotoKit, which cannot make an asset outside a photo library.
protocol PhotoImageRequesting: Sendable {
    func requestImage(
        targetSize: CGSize,
        options: PHImageRequestOptions,
        resultHandler: @escaping @Sendable (UIImage?, [AnyHashable: Any]?) -> Void
    ) -> PHImageRequestID

    func cancelImageRequest(_ requestID: PHImageRequestID)
}

struct PhotoKitAssetImageRequester: PhotoImageRequesting, Sendable {
    let asset: PHAsset
    let manager: PHImageManager

    func requestImage(
        targetSize: CGSize,
        options: PHImageRequestOptions,
        resultHandler: @escaping @Sendable (UIImage?, [AnyHashable: Any]?) -> Void
    ) -> PHImageRequestID {
        manager.requestImage(
            for: asset,
            targetSize: targetSize,
            // Always bounded: callers validate the size first, and the
            // maximum-size sentinel is the only size that wants `.default`.
            contentMode: .aspectFit,
            options: options,
            resultHandler: resultHandler
        )
    }

    func cancelImageRequest(_ requestID: PHImageRequestID) {
        manager.cancelImageRequest(requestID)
    }
}

@MainActor
struct ProgressivePhotoImageLoader {
    enum Defaults {
        /// The on-device step reads local storage only; it never waits on the network.
        static let localTimeout: Duration = .seconds(2)
        static let networkTimeout: Duration = .seconds(15)
    }

    let requester: any PhotoImageRequesting
    let cacheKey: PhotoImageCacheKey
    let cache: PhotoImageCache
    var localTimeout: Duration = Defaults.localTimeout
    var networkTimeout: Duration = Defaults.networkTimeout

    func load(
        targetSize: CGSize,
        onPreview: @MainActor (UIImage) -> Void
    ) async throws -> PhotoImageLoadOutcome {
        if let cachedImage = cache.image(for: cacheKey) {
            return .final(cachedImage)
        }

        let local = try await requestLocalImage(targetSize: targetSize)
        if let local, !local.isDegraded {
            cache.insert(local.image, for: cacheKey)
            return .final(local.image)
        }

        let preview = local?.image
        if let preview {
            onPreview(preview)
        }

        do {
            if let image = try await requestNetworkImage(targetSize: targetSize) {
                cache.insert(image, for: cacheKey)
                return .final(image)
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // A preview on screen is better than an error: the download
            // failure is expected without a network connection.
            guard preview != nil else { throw error }
        }

        guard let preview else {
            throw PhotoImageRequestError.imageUnavailable
        }
        return .previewOnly(preview)
    }

    /// Step 1: the best image already on the device. `.opportunistic` gives
    /// the local preview first, then the full-quality image if it is local too.
    private func requestLocalImage(targetSize: CGSize) async throws -> LocalPhotoImage? {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.isNetworkAccessAllowed = false
        options.isSynchronous = false

        let request = LocalPhotoImageRequest(requester: requester)
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                guard request.install(continuation) else { return }
                request.startTimeout(after: localTimeout)
                let requestID = requester.requestImage(
                    targetSize: targetSize,
                    options: options
                ) { image, info in
                    request.receive(image: image, info: info)
                }
                request.register(requestID)
            }
        } onCancel: {
            request.cancel()
        }
    }

    /// Step 2: the full-quality image, which PhotoKit may download from iCloud.
    private func requestNetworkImage(targetSize: CGSize) async throws -> UIImage? {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true
        options.isSynchronous = false

        let request = PhotoKitRequestCoordinator<UIImage?>(cancel: { [requester] in
            requester.cancelImageRequest($0)
        })
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                guard request.install(continuation) else { return }
                request.startTimeout(after: networkTimeout)
                let requestID = requester.requestImage(
                    targetSize: targetSize,
                    options: options
                ) { image, info in
                    if photoImageInfoFlag(PHImageCancelledKey, in: info) {
                        request.finish(with: .failure(CancellationError()))
                    } else if let error = info?[PHImageErrorKey] as? Error {
                        request.finish(with: .failure(error))
                    } else if photoImageInfoFlag(PHImageResultIsDegradedKey, in: info) {
                        return
                    } else if let image {
                        request.finish(with: .success(image))
                    } else {
                        request.finish(with: .failure(PhotoImageRequestError.imageUnavailable))
                    }
                }
                request.register(requestID)
            }
        } onCancel: {
            request.cancel()
        }
    }
}

struct LocalPhotoImage: Sendable {
    let image: UIImage
    /// `true` when this is PhotoKit's low-quality preview, not the requested quality.
    let isDegraded: Bool
}

/// The on-device request. Unlike `PhotoKitRequestCoordinator`, a timeout or a
/// failed last callback still returns the preview it already has.
final class LocalPhotoImageRequest: Sendable {
    private struct State {
        var continuation: CheckedContinuation<LocalPhotoImage?, Error>?
        var requestID: PHImageRequestID?
        var timeoutTask: Task<Void, Never>?
        var preview: UIImage?
        var isCancelled = false
        var isFinished = false
    }

    private let requester: any PhotoImageRequesting
    private let state = OSAllocatedUnfairLock(initialState: State())

    init(requester: any PhotoImageRequesting) {
        self.requester = requester
    }

    func install(_ continuation: CheckedContinuation<LocalPhotoImage?, Error>) -> Bool {
        let isInstalled = state.withLock { state in
            guard !state.isCancelled else { return false }
            state.continuation = continuation
            return true
        }
        if !isInstalled {
            continuation.resume(throwing: CancellationError())
        }
        return isInstalled
    }

    func register(_ requestID: PHImageRequestID) {
        let shouldCancel = state.withLock { state in
            state.requestID = requestID
            return state.isCancelled || state.isFinished
        }
        if shouldCancel {
            requester.cancelImageRequest(requestID)
        }
    }

    func startTimeout(after duration: Duration) {
        let timeoutTask = Task.detached { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.finishWithPreview(cancelRequest: true)
        }
        let shouldCancel = state.withLock { state in
            guard !state.isFinished else { return true }
            state.timeoutTask = timeoutTask
            return false
        }
        if shouldCancel { timeoutTask.cancel() }
    }

    func receive(image: UIImage?, info: [AnyHashable: Any]?) {
        if photoImageInfoFlag(PHImageCancelledKey, in: info) {
            finish(with: .failure(CancellationError()))
            return
        }
        if photoImageInfoFlag(PHImageResultIsDegradedKey, in: info) {
            if let image {
                state.withLock { $0.preview = image }
            }
            return
        }
        if let image, info?[PHImageErrorKey] == nil {
            finish(with: .success(LocalPhotoImage(image: image, isDegraded: false)))
        } else {
            // The last callback has no local full-quality image: the original
            // is in iCloud. Keep the preview, if there was one.
            finishWithPreview(cancelRequest: false)
        }
    }

    func cancel() {
        let cancellation = state.withLock { state in
            state.isCancelled = true
            let requestID = state.requestID
            guard !state.isFinished else {
                return (requestID, CheckedContinuation<LocalPhotoImage?, Error>?.none, Task<Void, Never>?.none)
            }
            state.isFinished = true
            defer {
                state.continuation = nil
                state.timeoutTask = nil
            }
            return (requestID, state.continuation, state.timeoutTask)
        }
        if let requestID = cancellation.0 {
            requester.cancelImageRequest(requestID)
        }
        cancellation.2?.cancel()
        cancellation.1?.resume(throwing: CancellationError())
    }

    private func finishWithPreview(cancelRequest: Bool) {
        let (preview, requestID) = state.withLock { state in
            (state.preview, cancelRequest ? state.requestID : nil)
        }
        finish(with: .success(preview.map { LocalPhotoImage(image: $0, isDegraded: true) }))
        if let requestID {
            requester.cancelImageRequest(requestID)
        }
    }

    private func finish(with result: Result<LocalPhotoImage?, Error>) {
        let completion = state.withLock { state -> (CheckedContinuation<LocalPhotoImage?, Error>?, Task<Void, Never>?)? in
            guard !state.isFinished else { return nil }
            state.isFinished = true
            defer {
                state.continuation = nil
                state.timeoutTask = nil
            }
            return (state.continuation, state.timeoutTask)
        }
        completion?.1?.cancel()
        completion?.0?.resume(with: result)
    }
}
#endif

func photoImageInfoFlag(_ key: String, in info: [AnyHashable: Any]?) -> Bool {
    (info?[key] as? NSNumber)?.boolValue ?? false
}
