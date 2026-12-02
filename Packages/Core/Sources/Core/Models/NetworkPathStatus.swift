import Foundation
import Network
import os

/// Whether the device has a network path, read only to skip work that cannot
/// succeed offline (an iCloud Photos download through PhotoKit), and to redo
/// that work when the path comes back.
///
/// Alike makes no network request of its own: this type only observes the path.
public final class NetworkPathStatus: Sendable {
    public static let shared = NetworkPathStatus(startsMonitor: true)

    private struct State {
        var status: NWPath.Status?
        var reconnectionContinuations: [UUID: AsyncStream<Void>.Continuation] = [:]
    }

    private let monitor: NWPathMonitor?
    private let state = OSAllocatedUnfairLock(initialState: State())

    /// `startsMonitor: false` is for tests, which feed statuses with `receive(_:)`.
    init(startsMonitor: Bool) {
        guard startsMonitor else {
            monitor = nil
            return
        }
        let monitor = NWPathMonitor()
        self.monitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            self?.receive(path.status)
        }
        monitor.start(queue: DispatchQueue(label: "com.alike.network-path-status", qos: .utility))
    }

    /// `true` only when the system reports no path. Before the first update the
    /// status is unknown, and unknown counts as online: a download that then
    /// fails costs a timeout, while a wrong "offline" would skip a download
    /// that could work.
    public var isOffline: Bool {
        state.withLock { $0.status == .unsatisfied }
    }

    /// Yields each time the path becomes satisfied after it was not. The first
    /// status after launch is not a reconnection. Each call returns its own
    /// stream; it ends when the caller's task is cancelled.
    public func reconnections() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let id = UUID()
            state.withLock { $0.reconnectionContinuations[id] = continuation }
            continuation.onTermination = { [weak self] _ in
                self?.state.withLock { $0.reconnectionContinuations[id] = nil }
            }
        }
    }

    /// - Returns: Whether this status was a reconnection.
    @discardableResult
    func receive(_ status: NWPath.Status) -> Bool {
        let (isReconnection, continuations) = state.withLock { state in
            let previous = state.status
            state.status = status
            guard let previous, previous != .satisfied, status == .satisfied else {
                return (false, [AsyncStream<Void>.Continuation]())
            }
            return (true, Array(state.reconnectionContinuations.values))
        }
        for continuation in continuations {
            continuation.yield()
        }
        return isReconnection
    }
}
