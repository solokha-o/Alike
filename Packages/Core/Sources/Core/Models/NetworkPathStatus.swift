import Foundation
import Network
import os

/// Whether the device has a network path, read only to skip work that cannot
/// succeed offline (an iCloud Photos download through PhotoKit).
///
/// Alike makes no network request of its own: this type only observes the path.
public final class NetworkPathStatus: Sendable {
    public static let shared = NetworkPathStatus()

    private let monitor = NWPathMonitor()
    private let status = OSAllocatedUnfairLock<NWPath.Status?>(initialState: nil)

    private init() {
        monitor.pathUpdateHandler = { [status] path in
            status.withLock { $0 = path.status }
        }
        monitor.start(queue: DispatchQueue(label: "com.alike.network-path-status", qos: .utility))
    }

    /// `true` only when the system reports no path. Before the first update the
    /// status is unknown, and unknown counts as online: a download that then
    /// fails costs a timeout, while a wrong "offline" would skip a download
    /// that could work.
    public var isOffline: Bool {
        status.withLock { $0 == .unsatisfied }
    }
}
