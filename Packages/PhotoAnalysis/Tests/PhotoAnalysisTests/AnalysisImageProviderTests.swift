import CoreGraphics
import Foundation
import Photos
import Testing
@testable import PhotoAnalysis

@Suite("Best Shot image request")
struct AnalysisImageProviderTests {
    private let asset = TestPHAsset(identifier: "asset-1")
    private let size = CGSize(width: 512, height: 512)

    @Test("A photo on the device is used without a download")
    func localImageSkipsDownload() async throws {
        let recorder = RequestRecorder(local: .image, network: .image)

        let image = try await AnalysisImageProvider.requestPreciseImage(
            asset: asset,
            targetSize: size,
            isOffline: { false },
            request: recorder.request
        )

        #expect(image != nil)
        #expect(recorder.fidelities == [.preciseLocal])
    }

    @Test("Online, a photo only in iCloud is downloaded")
    func onlineDownloadsICloudPhoto() async throws {
        let recorder = RequestRecorder(local: .none, network: .image)

        let image = try await AnalysisImageProvider.requestPreciseImage(
            asset: asset,
            targetSize: size,
            isOffline: { false },
            request: recorder.request
        )

        #expect(image != nil)
        #expect(recorder.fidelities == [.preciseLocal, .precise])
    }

    @Test("Offline, a photo only in iCloud returns nil without a download")
    func offlineSkipsDownload() async throws {
        let recorder = RequestRecorder(local: .failure, network: .image)

        let image = try await AnalysisImageProvider.requestPreciseImage(
            asset: asset,
            targetSize: size,
            isOffline: { true },
            request: recorder.request
        )

        #expect(image == nil)
        #expect(recorder.fidelities == [.preciseLocal])
    }

    @Test("Cancellation in the local request is not turned into a download")
    func cancellationPropagates() async {
        let recorder = RequestRecorder(local: .cancelled, network: .image)

        await #expect(throws: CancellationError.self) {
            _ = try await AnalysisImageProvider.requestPreciseImage(
                asset: asset,
                targetSize: size,
                isOffline: { false },
                request: recorder.request
            )
        }
        #expect(recorder.fidelities == [.preciseLocal])
    }

    @Test("Only the local request has network access off")
    func requestOptions() {
        #expect(!AnalysisImageProvider.Fidelity.preciseLocal.requestOptions.isNetworkAccessAllowed)
        #expect(AnalysisImageProvider.Fidelity.precise.requestOptions.isNetworkAccessAllowed)
        #expect(
            AnalysisImageProvider.Fidelity.preciseLocal.requestOptions.deliveryMode
                == AnalysisImageProvider.Fidelity.precise.requestOptions.deliveryMode
        )
        #expect(
            AnalysisImageProvider.Fidelity.preciseLocal.requestOptions.resizeMode
                == AnalysisImageProvider.Fidelity.precise.requestOptions.resizeMode
        )
    }
}

/// Answers each request from a script and records which fidelities were asked for.
private final class RequestRecorder {
    enum Answer {
        case image
        case none
        case failure
        case cancelled
    }

    private let local: Answer
    private let network: Answer
    private(set) var fidelities: [AnalysisImageProvider.Fidelity] = []

    init(local: Answer, network: Answer) {
        self.local = local
        self.network = network
    }

    func request(
        _: PHAsset,
        _: CGSize,
        _ fidelity: AnalysisImageProvider.Fidelity
    ) async throws -> CGImage? {
        fidelities.append(fidelity)
        switch fidelity == .preciseLocal ? local : network {
        case .image:
            return Self.makeImage()
        case .none:
            return nil
        case .failure:
            throw NSError(domain: "PHPhotosErrorDomain", code: 3_164)
        case .cancelled:
            throw CancellationError()
        }
    }

    private static func makeImage() -> CGImage? {
        CGContext(
            data: nil,
            width: 4,
            height: 4,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )?.makeImage()
    }
}
