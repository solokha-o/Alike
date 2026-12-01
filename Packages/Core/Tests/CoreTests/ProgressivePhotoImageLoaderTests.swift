#if canImport(UIKit)
import Foundation
import Photos
import Testing
import UIKit
@testable import Core

@MainActor
@Suite("Progressive photo image loading")
struct ProgressivePhotoImageLoaderTests {
    private let preview = UIImage()
    private let full = UIImage()
    private let networkError = NSError(domain: "PHPhotosErrorDomain", code: 3_164)

    @Test("Offline: the preview stays and the load ends as preview-only")
    func offlineKeepsPreview() async throws {
        let requester = FakePhotoImageRequester(
            local: [.degraded(preview), .inCloud],
            network: [.error(networkError)]
        )
        let cache = PhotoImageCache()
        var previews: [UIImage] = []

        let outcome = try await makeLoader(requester, cache: cache).load(targetSize: Self.size) {
            previews.append($0)
        }

        #expect(outcome.kind == .previewOnly)
        #expect(outcome.image === preview)
        #expect(previews.count == 1 && previews.first === preview)
        #expect(cache.image(for: Self.cacheKey) == nil)
    }

    @Test("Online: the preview shows first, then the downloaded image is cached")
    func onlineReplacesPreview() async throws {
        let requester = FakePhotoImageRequester(
            local: [.degraded(preview), .inCloud],
            network: [.degraded(preview), .final(full)]
        )
        let cache = PhotoImageCache()
        var previews: [UIImage] = []

        let outcome = try await makeLoader(requester, cache: cache).load(targetSize: Self.size) {
            previews.append($0)
        }

        #expect(outcome.kind == .final)
        #expect(outcome.image === full)
        #expect(previews.first === preview)
        #expect(cache.image(for: Self.cacheKey) === full)
    }

    @Test("A full-quality image on the device skips the network request")
    func localFullQualitySkipsNetwork() async throws {
        let requester = FakePhotoImageRequester(
            local: [.degraded(preview), .final(full)],
            network: [.error(networkError)]
        )

        let outcome = try await makeLoader(requester, cache: PhotoImageCache())
            .load(targetSize: Self.size) { _ in }

        #expect(outcome.kind == .final)
        #expect(outcome.image === full)
        #expect(requester.networkRequestCount == 0)
        #expect(requester.localOptions?.isNetworkAccessAllowed == false)
    }

    @Test("Without a preview, a failed download is still an error")
    func noPreviewFails() async {
        let requester = FakePhotoImageRequester(
            local: [.inCloud],
            network: [.error(networkError)]
        )

        await #expect(throws: (any Error).self) {
            _ = try await makeLoader(requester, cache: PhotoImageCache())
                .load(targetSize: Self.size) { _ in }
        }
    }

    @Test("Stalled requests time out to the preview instead of waiting forever")
    func stalledRequestsTimeOut() async throws {
        let requester = FakePhotoImageRequester(
            local: [.degraded(preview)],
            network: []
        )
        var loader = makeLoader(requester, cache: PhotoImageCache())
        loader.localTimeout = .milliseconds(50)
        loader.networkTimeout = .milliseconds(50)

        let outcome = try await loader.load(targetSize: Self.size) { _ in }

        #expect(outcome.kind == .previewOnly)
        #expect(outcome.image === preview)
        #expect(requester.cancelledRequestCount == 2)
    }

    @Test("A cached image returns without any request")
    func cachedImageSkipsRequests() async throws {
        let requester = FakePhotoImageRequester(local: [], network: [])
        let cache = PhotoImageCache()
        cache.insert(full, for: Self.cacheKey)

        let outcome = try await makeLoader(requester, cache: cache).load(targetSize: Self.size) { _ in }

        #expect(outcome.image === full)
        #expect(requester.localRequestCount == 0 && requester.networkRequestCount == 0)
    }

    @Test("Load state records a preview-only result and clears it on the next load")
    func loadStatePreviewOnly() {
        var state = PhotoImageLoadState()
        let generation = state.begin()
        #expect(state.accepts(generation: generation))

        let acceptedPreviewOnly = state.resolve(PhotoImageLoadOutcomeKind.previewOnly, generation: generation)
        #expect(acceptedPreviewOnly)
        #expect(state.phase == .loaded)
        #expect(state.isPreviewOnly)
        #expect(!state.accepts(generation: generation))

        let next = state.begin()
        #expect(!state.isPreviewOnly)
        #expect(!state.accepts(generation: generation))
        let acceptedFinal = state.resolve(PhotoImageLoadOutcomeKind.final, generation: next)
        #expect(acceptedFinal)
        #expect(!state.isPreviewOnly)
    }

    private static let size = CGSize(width: 300, height: 300)
    private static let cacheKey = PhotoImageCacheKey(
        assetIdentifier: "asset-1",
        modificationDate: nil,
        targetSize: size
    )

    private func makeLoader(
        _ requester: FakePhotoImageRequester,
        cache: PhotoImageCache
    ) -> ProgressivePhotoImageLoader {
        ProgressivePhotoImageLoader(requester: requester, cacheKey: Self.cacheKey, cache: cache)
    }
}

/// Replays scripted PhotoKit callbacks. The local request is the one with
/// network access off; an empty script never calls back (a stalled request).
private final class FakePhotoImageRequester: PhotoImageRequesting, @unchecked Sendable {
    enum Callback {
        case degraded(UIImage)
        case final(UIImage)
        case inCloud
        case error(Error)
    }

    private let lock = NSLock()
    private let local: [Callback]
    private let network: [Callback]
    private var nextID: PHImageRequestID = 1
    private(set) var localRequestCount = 0
    private(set) var networkRequestCount = 0
    private(set) var cancelledRequestCount = 0
    private(set) var localOptions: PHImageRequestOptions?

    init(local: [Callback], network: [Callback]) {
        self.local = local
        self.network = network
    }

    func requestImage(
        targetSize _: CGSize,
        options: PHImageRequestOptions,
        resultHandler: @escaping @Sendable (UIImage?, [AnyHashable: Any]?) -> Void
    ) -> PHImageRequestID {
        lock.lock()
        let script: [Callback]
        if options.isNetworkAccessAllowed {
            networkRequestCount += 1
            script = network
        } else {
            localRequestCount += 1
            localOptions = options
            script = local
        }
        let requestID = nextID
        nextID += 1
        lock.unlock()

        let callbacks = script
        DispatchQueue.main.async {
            for callback in callbacks {
                switch callback {
                case .degraded(let image):
                    resultHandler(image, [PHImageResultIsDegradedKey: NSNumber(value: true)])
                case .final(let image):
                    resultHandler(image, [PHImageResultIsDegradedKey: NSNumber(value: false)])
                case .inCloud:
                    resultHandler(nil, [PHImageResultIsInCloudKey: NSNumber(value: true)])
                case .error(let error):
                    resultHandler(nil, [PHImageErrorKey: error])
                }
            }
        }
        return requestID
    }

    func cancelImageRequest(_: PHImageRequestID) {
        lock.lock()
        cancelledRequestCount += 1
        lock.unlock()
    }
}
#endif
